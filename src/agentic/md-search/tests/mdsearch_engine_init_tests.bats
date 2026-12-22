#!/usr/bin/env bats
# =============================================================================
# src/agentic/md-search/tests/mdsearch_engine_init_tests.bats
# Tests for the md-search engine's init paths with a stub binary:
#   - md-search/init.sh builds the project index into storage, sweeps legacy
#   - memory/init.sh builds the shared global index when md-search is selected
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../../.." && pwd)"

  WORK="$(mktemp -d)"
  STUB_BIN="$WORK/bin"
  DEV_ROOT="$WORK/devroot"
  PROJECT="$WORK/project"
  CALL_LOG="$WORK/md-search-calls.log"
  mkdir -p "$STUB_BIN" "$DEV_ROOT/storage/global-memories" "$PROJECT"

  cat > "$STUB_BIN/md-search" <<'STUB'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "0.6.2"
  exit 0
fi
echo "$*" >> "${MD_SEARCH_CALL_LOG:?}"
command_name="${1:-}"
if [[ "${command_name}" == "index" && "${2:-}" == */corpus && "${MD_SEARCH_FAIL_WARMUP:-0}" == "1" ]]; then
  echo "embedding model download failed" >&2
  exit 1
fi
db=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --db-path) db="${2:-}"; shift 2 ;;
    *) shift ;;
  esac
done
if [[ "${command_name}" == "search" ]]; then
  echo '{"count": 2}'
  exit 0
fi
if [[ -n "$db" ]]; then
  mkdir -p "$(dirname "$db")"
  python3 - "$db" <<'PY'
import sqlite3
import sys

conn = sqlite3.connect(sys.argv[1])
conn.executescript(
    """
    CREATE TABLE IF NOT EXISTS metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL);
    CREATE TABLE IF NOT EXISTS documents (
      source_name TEXT NOT NULL, file_path TEXT NOT NULL,
      PRIMARY KEY (source_name, file_path)
    );
    CREATE TABLE IF NOT EXISTS chunks (
      id TEXT NOT NULL, source_name TEXT NOT NULL, file_path TEXT NOT NULL,
      PRIMARY KEY (source_name, id)
    );
    INSERT OR IGNORE INTO metadata (key, value) VALUES ('schema_version', '6');
    """
)
conn.commit()
conn.close()
PY
fi
exit 0
STUB
  chmod +x "$STUB_BIN/md-search"

  export XDG_CACHE_HOME="$WORK/cache"
  mkdir -p "$XDG_CACHE_HOME/devbot"
  export DEV_BOT_ROOT="$DEV_ROOT"
  export DEVBOT_MEMORY_SEARCH_PROVIDER=md-search
  export MD_SEARCH_CALL_LOG="$CALL_LOG"
  export PATH="$STUB_BIN:$PATH"
  export HOME="$WORK"
  unset MD_SEARCH_LOCAL_CACHE_DIR BUN_INSTALL
}

teardown() {
  rm -rf "$WORK" 2>/dev/null || true
}

# Every init warms the embedding model (index) and reranker (search --rerank)
# before the project/global index call — lines 0 and 1.
_project_build_line() {
  printf 'index %s --db-path %s' "$PROJECT/.agents/memory/latent" \
    "$DEV_ROOT/storage/.md-search/projects/$(basename "$PROJECT").db"
}

@test "md-search init.sh warms the models and builds the project index" {
  git -C "$PROJECT" init -q
  run bash "${MODULE_DIR}/init.sh" "$PROJECT"
  assert_success
  assert_output --partial "md-search project index written"
  [[ -f "$DEV_ROOT/storage/.md-search/projects/$(basename "$PROJECT").db" ]] \
    || fail "project index not written"
  run cat "$CALL_LOG"
  [[ "$(wc -l < "$CALL_LOG" | tr -d ' ')" -eq 3 ]] || fail "expected embedding + reranker warm-up + project build calls"
  assert_line --index 1 --partial "search model warm-up --rerank"
  assert_line --index 2 "$(_project_build_line)"
  [ ! -d "$PROJECT/.md-search" ] || fail "wrote a .md-search dir into the checkout"
  run grep -q '^\.md-search$' "$PROJECT/.git/info/exclude"
  assert_failure
}

@test "md-search init.sh removes a legacy in-checkout .md-search index" {
  git -C "$PROJECT" init -q
  mkdir -p "$PROJECT/.md-search"
  printf 'stale\n' > "$PROJECT/.md-search/index.db"
  # The writer leaves its SQLite sidecars beside the index.
  printf 'wal\n' > "$PROJECT/.md-search/index.db-wal"
  printf 'shm\n' > "$PROJECT/.md-search/index.db-shm"
  printf '%s\n' '# >>> DEVBOT - md-search' '.md-search' '# <<< DEVBOT - md-search' \
    >> "$PROJECT/.git/info/exclude"

  run bash "${MODULE_DIR}/init.sh" "$PROJECT"
  assert_success
  assert_output --partial "Removed legacy"
  [ ! -e "$PROJECT/.md-search/index.db" ] || fail "legacy index survived"
  [ ! -e "$PROJECT/.md-search/index.db-wal" ] || fail "legacy wal sidecar survived"
  [ ! -e "$PROJECT/.md-search/index.db-shm" ] || fail "legacy shm sidecar survived"
  [ ! -d "$PROJECT/.md-search" ] || fail "empty legacy .md-search dir survived"
  run grep -q '# >>> DEVBOT - md-search' "$PROJECT/.git/info/exclude"
  assert_failure
}

@test "md-search init.sh keeps unrelated files in a legacy .md-search dir" {
  git -C "$PROJECT" init -q
  mkdir -p "$PROJECT/.md-search"
  printf 'stale\n' > "$PROJECT/.md-search/index.db"
  printf 'wal\n' > "$PROJECT/.md-search/index.db-wal"
  printf 'mine\n' > "$PROJECT/.md-search/notes.txt"

  run bash "${MODULE_DIR}/init.sh" "$PROJECT"
  assert_success
  [ ! -e "$PROJECT/.md-search/index.db" ] || fail "legacy index survived"
  [ ! -e "$PROJECT/.md-search/index.db-wal" ] || fail "legacy wal sidecar survived"
  [ -f "$PROJECT/.md-search/notes.txt" ] || fail "unrelated file was deleted"
}

@test "md-search init.sh fails loudly when the model cannot be prepared" {
  run env MD_SEARCH_FAIL_WARMUP=1 bash "${MODULE_DIR}/init.sh" "$PROJECT"
  assert_failure
  assert_output --partial "embedding model could not be prepared"
}

# Build a PATH without the stub md-search, plus a fake bun whose install
# writes the stub binary under $BUN_INSTALL/bin (the installer's contract).
_prepare_missing_cli_env() {
  local install_bin="$WORK/installbin"
  export BUN_INSTALL="$WORK/healbun"
  mkdir -p "$install_bin" "$BUN_INSTALL/bin"
  local stub_source="$WORK/md-search-stub"
  cp "$STUB_BIN/md-search" "$stub_source"
  chmod +x "$stub_source"
  cat > "$install_bin/bun" <<'BUN'
#!/usr/bin/env bash
if [[ "${FAIL_INSTALL:-0}" == "1" ]]; then
  exit 1
fi
if [[ "${1:-}" == "add" && "${2:-}" == "-g" && "${3:-}" == "md-search" && -n "${MD_SEARCH_STUB_SOURCE:-}" ]]; then
  mkdir -p "${BUN_INSTALL}/bin"
  cp "${MD_SEARCH_STUB_SOURCE}" "${BUN_INSTALL}/bin/md-search"
  chmod +x "${BUN_INSTALL}/bin/md-search"
  exit 0
fi
exit 1
BUN
  chmod +x "$install_bin/bun"
  local filtered="" dir
  while IFS= read -r -d: dir; do
    [[ -n "$dir" && "$dir" != "$STUB_BIN" && "$dir" != "$install_bin" ]] || continue
    # Drop any host dir holding a real md-search, so the test controls absence.
    [[ -x "${dir}/md-search" ]] && continue
    filtered="${filtered:+$filtered:}$dir"
  done <<< "${PATH}:"
  MISSING_PATH="${install_bin}:${filtered}"
  export FAIL_INSTALL MD_SEARCH_STUB_SOURCE="$stub_source"
}

@test "md-search init.sh installs the CLI when it is missing" {
  _prepare_missing_cli_env

  run env PATH="$MISSING_PATH" bash "${MODULE_DIR}/init.sh" "$PROJECT"
  assert_success
  assert_output --partial "installing it now"
  assert_output --partial "md-search project index written"
  run cat "$CALL_LOG"
  # install.sh warms both models, then init warms them again before the build.
  [[ "$(wc -l < "$CALL_LOG" | tr -d ' ')" -eq 5 ]] || fail "expected install + init warm-ups + project build calls"
  assert_line --index 4 "$(_project_build_line)"
}

@test "md-search init.sh fails loudly when the CLI cannot be installed" {
  _prepare_missing_cli_env

  run env PATH="$MISSING_PATH" FAIL_INSTALL=1 bash "${MODULE_DIR}/init.sh" "$PROJECT"
  assert_failure
  assert_output --partial "md-search CLI could not be installed"
}

@test "memory/init.sh warms the models and builds the md-search global index" {
  local memory_init="${PROJECT_ROOT}/src/agentic/memory/init.sh"
  run bash "$memory_init" --global-only "$PROJECT"
  assert_success
  assert_output --partial "md-search global index written"
  [[ -f "$DEV_ROOT/storage/.md-search/index.db" ]] || fail "global index not written"
  run cat "$CALL_LOG"
  [[ "$(wc -l < "$CALL_LOG" | tr -d ' ')" -eq 3 ]] || fail "expected embedding + reranker warm-up + global build calls"
  assert_line --index 2 "$(printf 'index %s --db-path %s' "$DEV_ROOT/storage/global-memories" "$DEV_ROOT/storage/.md-search/index.db")"
  run test -d "$PROJECT/.agents/memory"
  assert_failure
}

@test "memory/init.sh installs a missing md-search CLI before the global build" {
  local memory_init="${PROJECT_ROOT}/src/agentic/memory/init.sh"
  _prepare_missing_cli_env

  run env PATH="$MISSING_PATH" bash "$memory_init" --global-only "$PROJECT"
  assert_success
  assert_output --partial "installing it now"
  assert_output --partial "md-search global index written"
  [[ -f "$DEV_ROOT/storage/.md-search/index.db" ]] || fail "global index not written"
  run cat "$CALL_LOG"
  # install.sh warms both models, then memory init warms them again before the build.
  [[ "$(wc -l < "$CALL_LOG" | tr -d ' ')" -eq 5 ]] || fail "expected install + init warm-ups + global build calls"
  assert_line --index 4 "$(printf 'index %s --db-path %s' "$DEV_ROOT/storage/global-memories" "$DEV_ROOT/storage/.md-search/index.db")"
}
