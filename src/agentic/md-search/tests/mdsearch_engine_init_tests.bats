#!/usr/bin/env bats
# =============================================================================
# src/agentic/md-search/tests/mdsearch_engine_init_tests.bats
# Tests for the md-search engine's init paths with a stub binary:
#   - md-search/init.sh builds the project index and excludes .md-search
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
db=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --db-path) db="${2:-}"; shift 2 ;;
    *) shift ;;
  esac
done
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
}

teardown() {
  rm -rf "$WORK" 2>/dev/null || true
}

@test "md-search init.sh builds the project index and excludes .md-search" {
  git -C "$PROJECT" init -q
  run bash "${MODULE_DIR}/init.sh" "$PROJECT"
  assert_success
  assert_output --partial "md-search project index written"
  [[ -f "$PROJECT/.md-search/index.db" ]] || fail "project index not written"
  run cat "$CALL_LOG"
  assert_output "$(printf 'index %s --db-path %s' "$PROJECT/.agents/memory/latent" "$PROJECT/.md-search/index.db")"
  run grep -q '^\.md-search$' "$PROJECT/.git/info/exclude"
  assert_success
}

@test "md-search init.sh fails loudly when the CLI is missing" {
  local empty_bin="$WORK/empty-bin"
  mkdir -p "$empty_bin"
  # Keep coreutils on PATH but hide the stub md-search.
  local filtered="" dir
  while IFS= read -r -d: dir; do
    [[ -n "$dir" && "$dir" != "$STUB_BIN" ]] || continue
    filtered="${filtered:+$filtered:}$dir"
  done <<< "${PATH}:"
  run env PATH="$filtered" bash "${MODULE_DIR}/init.sh" "$PROJECT"
  assert_failure
  assert_output --partial "md-search CLI not found"
}

@test "memory/init.sh builds the md-search global index when provider is md-search" {
  local memory_init="${PROJECT_ROOT}/src/agentic/memory/init.sh"
  run bash "$memory_init" --global-only "$PROJECT"
  assert_success
  assert_output --partial "md-search global index written"
  [[ -f "$DEV_ROOT/storage/.md-search/index.db" ]] || fail "global index not written"
  run cat "$CALL_LOG"
  assert_output "$(printf 'index %s --db-path %s' "$DEV_ROOT/storage/global-memories" "$DEV_ROOT/storage/.md-search/index.db")"
  run test -d "$PROJECT/.agents/memory"
  assert_failure
}
