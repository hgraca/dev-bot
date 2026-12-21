#!/usr/bin/env bats
# Tests for branch-aware memory indexing.
#
# The reindex engine records the indexed {branch, provider, tree_sha} beside
# the project's storage index (storage/.md{search,ctx}/projects/<project>.*)
# and, with --ensure, rebuilds only when the record no longer matches the
# current checkout. These tests pin that contract at the engine boundary (the
# query path delegates to it); the record format is part of the interface.

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  TOOL="$MODULE_DIR/tools/reindex-passive-memories.sh"

  WORK="$(mktemp -d)"
  export XDG_CACHE_HOME="$WORK"

  # Pin the mdctx engine so dispatch is deterministic (default engine is
  # md-search, but the machine config must not leak in).
  export DEVBOT_MEMORY_SEARCH_PROVIDER=mdctx

  # Sandbox devbot root: the global store the engine also builds, isolated from
  # the real install. It deliberately has no src/ — provider/project-dir
  # resolution falls back to defaults, exactly like a minimal install.
  export DEV_BOT_ROOT="$WORK/devroot"
  mkdir -p "$DEV_BOT_ROOT/storage/global-memories" \
           "$DEV_BOT_ROOT/storage/.mdctx/projects"

  # Fake mdctx that records its argv so a test can tell whether a build ran.
  STUB_DIR="$WORK/bin"
  mkdir -p "$STUB_DIR"
  _write_mdctx_stub

  export MDCTX_CALL_LOG="$WORK/mdctx-calls.log"
  : > "$MDCTX_CALL_LOG"
}

teardown() {
  rm -rf "$WORK"
}

# The default fake mdctx: records its argv and writes the -o index exactly as
# the real engine does (version, a root relative to the index file, an entries
# map), so the row's completeness check accepts it. An index a build never
# wrote fails the row.
_write_mdctx_stub() {
  cat > "$STUB_DIR/mdctx" <<'SCRIPT'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then
  echo "0.1.0"
  exit 0
fi
echo "$*" >> "${MDCTX_CALL_LOG:?MDCTX_CALL_LOG unset}"
corpus=""
out=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    build) corpus="${2:-}"; shift 2 ;;
    -o|--output) out="${2:-}"; shift 2 ;;
    *) shift ;;
  esac
done
python3 - "$corpus" "$out" <<'PY'
import json
import os
import sys

corpus, out = sys.argv[1], sys.argv[2]
json.dump(
    {
        "version": 1,
        "root": os.path.relpath(corpus, os.path.dirname(out)),
        "entries": {},
    },
    open(out, "w"),
)
PY
SCRIPT
  chmod +x "$STUB_DIR/mdctx"
}

# ── Fixtures ─────────────────────────────────────────────────────────────────

# A git-backed project with a committed latent vault (so the vault tree sha
# resolves). Default branch is forced to main so assertions are deterministic.
_make_git_project() {
  local proj="$1"
  mkdir -p "$proj/.agents/memory/latent" "$proj/.agents/logs"
  printf 'note main\n' > "$proj/.agents/memory/latent/note.md"
  git -C "$proj" init -q
  git -C "$proj" symbolic-ref HEAD refs/heads/main
  git -C "$proj" config user.email test@example.com
  git -C "$proj" config user.name Test
  git -C "$proj" add -A
  git -C "$proj" commit -qm "init vault"
}

_record_path() { echo "$DEV_BOT_ROOT/storage/.mdctx/projects/$(basename "$1").record.json"; }
_project_index() { echo "$DEV_BOT_ROOT/storage/.mdctx/projects/$(basename "$1").json"; }

# A complete index for every row the sandbox builds — the state a completed
# build leaves, which is what the record's fast path assumes. The engine refuses
# to call a row current when its index is missing, truncated or rooted elsewhere.
_seed_indices() {
  local proj="$1"
  mkdir -p "$DEV_BOT_ROOT/storage/.mdctx/projects"
  printf '{"version":1,"root":"%s","entries":{}}\n' \
    "$proj/.agents/memory/latent" > "$(_project_index "$proj")"
  printf '{"version":1,"root":"../global-memories","entries":{}}\n' \
    > "$DEV_BOT_ROOT/storage/.mdctx/context-index.json"
}

_record_field() {
  python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get(sys.argv[2],""))' "$1" "$2"
}

_vault_tree_sha() {
  git -C "$1" rev-parse "HEAD:.agents/memory/latent"
}

_collections_fingerprint() {
  python3 - "${1}/.agents/memory/latent" "${DEV_BOT_ROOT}/storage/global-memories" <<'PY'
import hashlib
import os
import sys

digest = hashlib.sha256()


def add(value):
    digest.update(value.encode() if isinstance(value, str) else value)
    digest.update(b"\0")


project_memory = sys.argv[1]
global_root = sys.argv[2]
project_root = os.path.dirname(os.path.dirname(os.path.dirname(project_memory)))
devbot_root = os.path.dirname(os.path.dirname(global_root))
for key, path, physical, index_path in sorted(
    [
        (
            "project",
            project_memory,
            os.path.basename(project_root),
            os.path.join(
                devbot_root, "storage", ".mdctx", "projects",
                os.path.basename(project_root) + ".json",
            ),
        ),
        (
            "global",
            global_root,
            "dev-bot-global",
            os.path.join(os.path.dirname(global_root), ".mdctx", "context-index.json"),
        ),
    ]
):
    add(key)
    add(path)
    add("0")
    add(physical)
    add(index_path)
    add("1" if os.path.isdir(path) else "0")
    if not os.path.isdir(path):
        continue
    for dirpath, dirnames, filenames in os.walk(path, followlinks=False):
        dirnames.sort()
        for name in sorted(filenames):
            if not name.endswith((".md", ".mdx")):
                continue
            file_path = os.path.join(dirpath, name)
            if os.path.islink(file_path):
                continue
            stat = os.stat(file_path)
            add(os.path.relpath(file_path, path))
            add(str(stat.st_size))
            add(str(stat.st_mtime_ns))
print(digest.hexdigest())
PY
}

_write_record() {
  local record="$1" proj="$2" branch="$3" provider="$4" tree_sha="$5"
  local fingerprint collections_fp latent global map_json shared global_fp
  latent="${proj}/.agents/memory/latent"
  global="${DEV_BOT_ROOT}/storage/global-memories"
  shared="$(cd "${MODULE_DIR}/../../_shared" && pwd)"
  fingerprint="$(PATH="$STUB_DIR:$PATH" bash "$TOOL" --fingerprint "${latent}")"
  global_fp="$(PATH="$STUB_DIR:$PATH" bash "$TOOL" --fingerprint "${global}")"
  collections_fp="$(_collections_fingerprint "$proj")"
  # The map is keyed by each row's identity: (physical, index), the pair the
  # row dedupe uses. Both are derived the way the resolver derives them.
  map_json="$(python3 - "${shared}" "${proj}" "${DEV_BOT_ROOT}" "${fingerprint}" "${global_fp}" <<'RECORD_MAP'
import json
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
import memory_collections as m

proj = Path(sys.argv[2]).resolve()
root = Path(sys.argv[3]).resolve()
project_index = m.project_index_path(proj, root, "mdctx")
print(
    json.dumps(
        {
            "%s|%s" % (m._project_name(proj), project_index): sys.argv[4],
            "%s|%s" % (m.GLOBAL_COLLECTION, root / "storage" / ".mdctx" / "context-index.json"): sys.argv[5],
        }
    )
)
RECORD_MAP
)"
  python3 -c '
import json, sys
json.dump(
    {
        "branch": sys.argv[2],
        "provider": sys.argv[3],
        "tree_sha": sys.argv[4],
        "corpus": "latent",
        "corpus_fingerprint": sys.argv[5],
        "collections_fingerprint": sys.argv[6],
        "collection_fingerprints": json.loads(sys.argv[7]),
        "recorded_at": "2026-01-01T00:00:00Z",
    },
    open(sys.argv[1], "w"),
)
' "$record" "$branch" "$provider" "$tree_sha" "$fingerprint" "$collections_fp" "${map_json}"
}

# ── AC1: missing record → build + record ─────────────────────────────────────

@test "--ensure: builds and records the branch when no record exists" {
  local proj="$WORK/project-record"
  _make_git_project "$proj"
  local record
  record="$(_record_path "$proj")"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --ensure
  cd "$WORK"

  assert_success
  [ -f "$record" ] || fail "no branch record written"
  [ "$(_record_field "$record" branch)" = "main" ]
  [ "$(_record_field "$record" provider)" = "mdctx" ]
  [ "$(_record_field "$record" tree_sha)" = "$(_vault_tree_sha "$proj")" ]
  grep -q "build" "$MDCTX_CALL_LOG"
}

# ── AC4: current record → no build ───────────────────────────────────────────

@test "--ensure: no-op when branch, provider and tree_sha all match" {
  local proj="$WORK/project-current"
  _make_git_project "$proj"
  _seed_indices "$proj"
  _write_record "$(_record_path "$proj")" "$proj" main mdctx "$(_vault_tree_sha "$proj")"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --ensure
  cd "$WORK"

  assert_success
  # No engine invocation at all — the fast path must not rebuild.
  [ ! -s "$MDCTX_CALL_LOG" ] || fail "expected no build, got: $(cat "$MDCTX_CALL_LOG")"
}

# ── AC1: branch change → rebuild, record rewritten ───────────────────────────

@test "--ensure: rebuilds and rewrites the record when the branch changed" {
  local proj="$WORK/project-branch"
  _make_git_project "$proj"
  _write_record "$(_record_path "$proj")" "$proj" main mdctx "$(_vault_tree_sha "$proj")"

  git -C "$proj" checkout -q -b feature/other
  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --ensure
  cd "$WORK"

  assert_success
  grep -q "build" "$MDCTX_CALL_LOG"
  [ "$(_record_field "$(_record_path "$proj")" branch)" = "feature/other" ]
}

# ── AC2: same branch, vault content changed → rebuild ────────────────────────

@test "--ensure: rebuilds when the vault tree sha changed on the same branch" {
  local proj="$WORK/project-tree"
  _make_git_project "$proj"
  _write_record "$(_record_path "$proj")" "$proj" main mdctx "$(_vault_tree_sha "$proj")"

  printf 'another note\n' > "$proj/.agents/memory/latent/another.md"
  git -C "$proj" add -A
  git -C "$proj" commit -qm "add vault note"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --ensure
  cd "$WORK"

  assert_success
  grep -q "build" "$MDCTX_CALL_LOG"
  [ "$(_record_field "$(_record_path "$proj")" tree_sha)" = "$(_vault_tree_sha "$proj")" ]
}

@test "--ensure: rebuilds a record written without a corpus marker" {
  local proj="$WORK/project-legacy-corpus"
  _make_git_project "$proj"
  # A pre-change record has no corpus marker; it may describe a latent-only index.
  python3 -c '
import json, sys
json.dump(
    {
        "branch": "main",
        "provider": "mdctx",
        "tree_sha": sys.argv[2],
        "recorded_at": "2026-01-01T00:00:00Z",
    },
    open(sys.argv[1], "w"),
)
' "$(_record_path "$proj")" "$(_vault_tree_sha "$proj")"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --ensure
  cd "$WORK"

  assert_success
  grep -q "build" "$MDCTX_CALL_LOG"
  [ "$(_record_field "$(_record_path "$proj")" corpus)" = "latent" ]
}

@test "--ensure: rebuilds when a note moves on disk without a commit" {
  local proj="$WORK/project-moved-note"
  _make_git_project "$proj"
  _write_record "$(_record_path "$proj")" "$proj" main mdctx "$(_vault_tree_sha "$proj")"

  mv "$proj/.agents/memory/latent/note.md" "$proj/.agents/memory/latent/moved.md"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --ensure
  cd "$WORK"

  assert_success
  grep -q "build" "$MDCTX_CALL_LOG"
}

# ── AC3: unrelated commit → no rebuild ───────────────────────────────────────

@test "--ensure: no-op for an unrelated commit on the same branch" {
  local proj="$WORK/project-unrelated"
  _make_git_project "$proj"
  _seed_indices "$proj"
  _write_record "$(_record_path "$proj")" "$proj" main mdctx "$(_vault_tree_sha "$proj")"

  printf 'readme\n' > "$proj/README.md"
  git -C "$proj" add README.md
  git -C "$proj" commit -qm "docs: add readme"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --ensure
  cd "$WORK"

  assert_success
  [ ! -s "$MDCTX_CALL_LOG" ] || fail "expected no build, got: $(cat "$MDCTX_CALL_LOG")"
}

# ── engine switch → rebuild ──────────────────────────────────────────────────

@test "--ensure: rebuilds when the recorded provider differs from the current one" {
  local proj="$WORK/project-provider"
  _make_git_project "$proj"
  # Recorded engine is qmd; current engine is mdctx → the mdctx index is absent.
  _write_record "$(_record_path "$proj")" "$proj" main qmd "$(_vault_tree_sha "$proj")"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --ensure
  cd "$WORK"

  assert_success
  grep -q "build" "$MDCTX_CALL_LOG"
  [ "$(_record_field "$(_record_path "$proj")" provider)" = "mdctx" ]
}

# ── AC5: rebuild failure is fail-open ────────────────────────────────────────

@test "--ensure: rebuild failure warns on stderr, reports stale JSON on stdout" {
  local proj="$WORK/project-fail"
  _make_git_project "$proj"
  cat > "$STUB_DIR/mdctx" <<'SCRIPT'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then echo "0.1.0"; exit 0; fi
echo "boom" >&2
exit 1
SCRIPT
  chmod +x "$STUB_DIR/mdctx"

  cd "$proj"
  env PATH="$STUB_DIR:$PATH" bash "$TOOL" --ensure \
    >"$WORK/ensure-out.json" 2>"$WORK/ensure-err.txt"
  local rc=$?
  cd "$WORK"

  # Fail-open: exit 0, caller proceeds on the existing index.
  [ "$rc" -eq 0 ] || fail "expected exit 0 (fail-open), got $rc"
  # stdout is the JSON status contract — it must parse, and must not claim
  # freshness. (The old bug: the WARN polluted stdout, so a json.load by the
  # caller failed and was read as success.)
  run python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["status"])' \
    "$WORK/ensure-out.json"
  assert_success
  assert_output "stale"
  # The warning must be visible to the caller on stderr, not swallowed.
  run cat "$WORK/ensure-err.txt"
  assert_output --partial "WARN"
  [ ! -f "$(_record_path "$proj")" ] || fail "recorded a failed build"
}

# ── --sync: foreground build ─────────────────────────────────────────────────

@test "--sync: builds in the foreground and records the branch" {
  local proj="$WORK/project-sync"
  _make_git_project "$proj"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --sync
  cd "$WORK"

  assert_success
  # Foreground: the build is already recorded when --sync returns.
  grep -q "build" "$MDCTX_CALL_LOG"
  [ -f "$(_record_path "$proj")" ] || fail "no branch record written"
  # Foreground mode leaves no background pid behind.
  [ ! -f "$WORK/devbot/reindex-memories.pid" ]
}

# ── AC8: the record is state, not a session log ──────────────────────────────

@test "the branch record lives beside the storage index, outside the project logs" {
  local proj="$WORK/project-rotate"
  _make_git_project "$proj"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --sync
  cd "$WORK"

  assert_success
  [ -f "$(_record_path "$proj")" ] || fail "no branch record written"
  [ ! -e "$proj/.agents/logs/memory-index-branch.json" ] \
    || fail "record still written into the project logs"
  [[ "$(_record_path "$proj")" == "$DEV_BOT_ROOT/storage/"* ]] \
    || fail "record not under dev-bot storage: $(_record_path "$proj")"
}

# ── Parser robustness ────────────────────────────────────────────────────────

@test "valueless --file / --worktree terminate instead of hanging" {
  # `shift 2` with one arg left fails and leaves $1 unchanged — the parser used
  # to spin forever on a valueless flag (reachable from an agent-supplied MCP
  # arg). Any non-124 exit proves the loop terminates.
  local proj="$WORK/project-args"
  _make_git_project "$proj"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" timeout 10 bash "$TOOL" --file
  local file_status="$status"
  run env PATH="$STUB_DIR:$PATH" timeout 10 bash "$TOOL" --worktree
  local worktree_status="$status"
  cd "$WORK"

  [ "$file_status" -ne 124 ] || fail "parser hung on a valueless --file"
  [ "$worktree_status" -ne 124 ] || fail "parser hung on a valueless --worktree"
}

# ── Build lock: foreground builds never run unlocked ─────────────────────────

# Hold the build lock (the flock the background job keeps via its inherited
# fd 200) for longer than the ensure cap.
_hold_build_lock() {
  mkdir -p "$WORK/devbot"
  # stdio to /dev/null: otherwise the background child inherits the caller's
  # `$(...)` pipe and the substitution would block until the child exits.
  (
    exec 200>"$WORK/devbot/reindex-memories.lock"
    { flock -n 200 2>/dev/null || python3 -c 'import fcntl; fcntl.flock(200, fcntl.LOCK_EX|fcntl.LOCK_NB)' 2>/dev/null; } || exit 1
    sleep 5
  ) >/dev/null 2>&1 &
  echo $!
}

@test "--ensure: returns stale and does not build when the build lock is held" {
  local proj="$WORK/project-lock-ensure"
  _make_git_project "$proj"
  local holder
  holder="$(_hold_build_lock)"
  sleep 0.3

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" REINDEX_ENSURE_WAIT=1 bash "$TOOL" --ensure
  cd "$WORK"
  kill "$holder" 2>/dev/null || true

  assert_success
  assert_output --partial '"status":"stale"'
  assert_output --partial "build-lock-timeout"
  # An unlocked build must never happen: no engine call, no record.
  [ ! -s "$MDCTX_CALL_LOG" ] || fail "built while the lock was held"
  [ ! -f "$(_record_path "$proj")" ] || fail "recorded while the lock was held"
}

@test "--sync: returns stale and does not build when the build lock is held" {
  local proj="$WORK/project-lock-sync"
  _make_git_project "$proj"
  local holder
  holder="$(_hold_build_lock)"
  sleep 0.3

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" REINDEX_ENSURE_WAIT=1 bash "$TOOL" --sync
  cd "$WORK"
  kill "$holder" 2>/dev/null || true

  assert_success
  assert_output --partial '"status":"stale"'
  assert_output --partial "build-lock-timeout"
  [ ! -s "$MDCTX_CALL_LOG" ] || fail "built while the lock was held"
}

# ── Record snapshot: names the built checkout, not the current one ───────────

@test "record describes the checkout the build started from (HEAD moved mid-build)" {
  local proj="$WORK/project-race"
  _make_git_project "$proj"
  local record
  record="$(_record_path "$proj")"

  # The stub switches the repo to another branch while the engine "runs",
  # simulating a branch switch during a build.
  cat > "$STUB_DIR/mdctx" <<SCRIPT
#!/usr/bin/env bash
if [[ "\${1:-}" == "--version" ]]; then echo "0.1.0"; exit 0; fi
echo "\$*" >> "\${MDCTX_CALL_LOG:?}"
python3 - "\$2" "\$4" <<'PY'
import json, os, sys
corpus, out = sys.argv[1], sys.argv[2]
json.dump({"version": 1,
           "root": os.path.relpath(corpus, os.path.dirname(out)),
           "entries": {}}, open(out, "w"))
PY
git -C "$proj" checkout -q -b moved-mid-build 2>/dev/null || true
exit 0
SCRIPT
  chmod +x "$STUB_DIR/mdctx"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --sync
  cd "$WORK"

  assert_success
  # The build started on main; the record must not claim the branch HEAD moved to.
  [ "$(_record_field "$record" branch)" = "main" ] \
    || fail "record captured the post-build branch: $(_record_field "$record" branch)"
}

# ── Published index is atomic (ARC-1161) ─────────────────────────────────────
#
# mdctx truncates its -o file to zero bytes before writing it, so a build that
# a restart kills mid-write leaves a partial index in place — and the freshness
# record, which describes the corpus and not the file, still answers `current`.
# The engine therefore builds beside the destination and publishes with a
# rename: a reader sees the previous complete index, or the new one, never a
# truncated file.

@test "--sync: a build killed mid-write leaves the published index intact" {
  local proj="$WORK/project-interrupted"
  _make_git_project "$proj"
  local index="$(_project_index "$proj")"
  local previous='{"version":1,"root":"../.agents/memory/latent","entries":{"note.md":{}}}'
  mkdir -p "$(dirname "$index")"
  printf '%s\n' "$previous" > "$index"

  # Truncate the output, write a partial payload, then die the way a killed
  # build does (SIGKILL: no exit code, no cleanup of the engine's own).
  cat > "$STUB_DIR/mdctx" <<'SCRIPT'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then echo "0.1.0"; exit 0; fi
out=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -o|--output) out="${2:-}"; shift 2 ;;
    *) shift ;;
  esac
done
printf '{"version":1,"root":"../.agents/memory/latent","entries":{"no' > "$out"
kill -9 $$
SCRIPT
  chmod +x "$STUB_DIR/mdctx"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --sync
  cd "$WORK"

  # Fail-open, and honest about it.
  assert_output --partial '"status":"stale"'
  # The published index is byte-identical: the killed build never replaced it.
  [ "$(cat "$index")" = "$previous" ] \
    || fail "a killed build replaced the published index"
  # The record must not claim a build that never produced an index.
  [ ! -f "$(_record_path "$proj")" ] || fail "recorded a killed build"
  # The engine cleaned the partial sibling it built.
  [ -z "$(compgen -G "${index}.tmp*")" ] || fail "left a sibling index behind"
}

@test "--sync: a failing build discards its sibling index and keeps the old one" {
  local proj="$WORK/project-failed-build"
  _make_git_project "$proj"
  local index="$(_project_index "$proj")"
  mkdir -p "$(dirname "$index")"
  printf '{"version":1,"root":"x","entries":{"note.md":{}}}\n' > "$index"

  cat > "$STUB_DIR/mdctx" <<'SCRIPT'
#!/usr/bin/env bash
if [[ "${1:-}" == "--version" ]]; then echo "0.1.0"; exit 0; fi
out=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -o|--output) out="${2:-}"; shift 2 ;;
    *) shift ;;
  esac
done
printf 'partial' > "$out"
exit 3
SCRIPT
  chmod +x "$STUB_DIR/mdctx"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --sync
  cd "$WORK"

  assert_output --partial '"status":"stale"'
  run cat "$index"
  assert_output --partial '"note.md"'
  [ -z "$(compgen -G "${index}.tmp*")" ] || fail "left a sibling index behind"
}

@test "--sync: a successful build publishes the sibling index it wrote" {
  local proj="$WORK/project-published"
  _make_git_project "$proj"
  local index="$(_project_index "$proj")"
  local call_log="$MDCTX_CALL_LOG"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --sync
  cd "$WORK"

  assert_success
  # The engine builds beside the destination, never onto the live file.
  grep -qE -- " -o ${index}\.tmp$" "$call_log" \
    || fail "built in place: $(cat "$call_log")"
  python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$index" \
    || fail "published index in $index does not parse"
  [ -z "$(compgen -G "${index}.tmp*")" ] || fail "left the sibling index behind"
}

@test "--ensure: a damaged index is rebuilt even though the record still matches" {
  local proj="$WORK/project-damaged-index"
  _make_git_project "$proj"
  local index="$(_project_index "$proj")"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --sync
  cd "$WORK"
  assert_success
  local before
  before="$(wc -l < "$MDCTX_CALL_LOG")"

  # A kill mid-write (or a full disk) leaves a truncated index; the record, which
  # describes the corpus, still matches it.
  printf '{"version":1,"root":"../.agents/memory/latent","entries":{"no' > "$index"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --ensure
  cd "$WORK"

  assert_success
  [ "$(wc -l < "$MDCTX_CALL_LOG")" -gt "$before" ] \
    || fail "an unparseable index was vouched for by the record"
  python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$index" \
    || fail "the rebuild did not repair the index"
}

@test "--ensure: an index rewritten to the wrong corpus root is rebuilt" {
  local proj="$WORK/project-empty-rewrite"
  _make_git_project "$proj"
  local index="$(_project_index "$proj")"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --sync
  cd "$WORK"
  assert_success
  local before
  before="$(wc -l < "$MDCTX_CALL_LOG")"

  # `mdctx search` cannot read a damaged index: it degrades to an empty index
  # rooted at the index's own directory and WRITES it back. That file parses, so
  # a parse-only check would let the record vouch for an empty index for good.
  printf '{"version":1,"root":".","entries":{}}\n' > "$index"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --ensure
  cd "$WORK"

  assert_success
  [ "$(wc -l < "$MDCTX_CALL_LOG")" -gt "$before" ] \
    || fail "an index rooted at the wrong corpus was called current"
  run python3 -c '
import json, sys
data = json.load(open(sys.argv[1]))
print(data["root"])
' "$index"
  assert_output "$(python3 -c 'import os,sys; print(os.path.relpath(sys.argv[1], sys.argv[2]))' "$proj/.agents/memory/latent" "$(dirname "$index")")"
}


# ── Record write is atomic / does not follow a symlink ───────────────────────

@test "record write replaces a symlink at the record path instead of following it" {
  local proj="$WORK/project-symlink"
  _make_git_project "$proj"
  mkdir -p "$proj/.agents/logs"
  local victim="$WORK/victim.txt"
  printf 'do not touch\n' > "$victim"
  ln -s "$victim" "$(_record_path "$proj")"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --sync
  cd "$WORK"

  assert_success
  # Write-then-rename swaps the symlink for a real record; it must never be
  # used as the write target.
  [ ! -L "$(_record_path "$proj")" ] || fail "record path is still a symlink"
  run cat "$victim"
  assert_output "do not touch"
  [ "$(_record_field "$(_record_path "$proj")" branch)" = "main" ]
}

@test "a symlink planted at the record's temp path is never written through" {
  local proj="$WORK/project-temp-symlink"
  _make_git_project "$proj"
  local victim="$WORK/temp-victim.txt"
  printf 'do not touch\n' >"$victim"

  # The engine's $$ is the PID of the shell that execs it, so publish that PID
  # and hold the build until the symlink is in place at `${record}.tmp.<pid>` —
  # the guessable name a predictable temp path would use.
  cd "$proj"
  env PATH="$STUB_DIR:$PATH" bash -c '
    printf "%s" "$$" >"$1"
    for _ in $(seq 1 200); do
      [ -e "$2" ] && exec bash "$3" --sync
      sleep 0.05
    done
    exit 1
  ' _ "$WORK/tool.pid" "$WORK/go" "$TOOL" &
  local pid=$!
  local waited=0
  while [ ! -s "$WORK/tool.pid" ] && [ "$waited" -lt 200 ]; do
    sleep 0.05
    waited=$((waited + 1))
  done
  if [ ! -s "$WORK/tool.pid" ]; then
    : >"$WORK/go"            # release the child, which is bounded anyway
    wait "$pid" 2>/dev/null || true
    fail "the engine never published its pid"
  fi
  ln -s "$victim" "$(_record_path "$proj").tmp.$(cat "$WORK/tool.pid")"
  : >"$WORK/go"
  wait "$pid"
  cd "$WORK"

  run cat "$victim"
  assert_output "do not touch"
  [ ! -L "$(_record_path "$proj")" ] || fail "record path is still a symlink"
  [ "$(_record_field "$(_record_path "$proj")" branch)" = "main" ]
}

@test "a symlink to a directory at the record path is replaced, not filled" {
  local proj="$WORK/project-dir-symlink"
  _make_git_project "$proj"
  local planted="$WORK/planted-dir"
  mkdir -p "$planted"
  ln -s "$planted" "$(_record_path "$proj")"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --sync
  cd "$WORK"

  assert_success
  # `mv` moves the file into a symlinked directory instead of replacing it.
  run ls -A "$planted"
  assert_output ""
  [ ! -L "$(_record_path "$proj")" ] || fail "record path is still a symlink"
  [ "$(_record_field "$(_record_path "$proj")" branch)" = "main" ]
}

# ── Record escaping ──────────────────────────────────────────────────────────

@test "record stays valid JSON for a branch name containing a double quote" {
  local proj="$WORK/project-quote"
  _make_git_project "$proj"
  # A double quote is legal in a git ref name (check-ref-format accepts it), so
  # raw interpolation would emit a malformed record.
  git -C "$proj" checkout -q -b 'feat"quote'

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --sync
  cd "$WORK"
  assert_success

  run python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["branch"])' \
    "$(_record_path "$proj")"
  assert_success
  assert_output 'feat"quote'
}

@test "--ensure: a missing global root becoming empty forces a rebuild" {
  local proj="$WORK/project-global-missing"
  _make_git_project "$proj"
  rmdir "$DEV_BOT_ROOT/storage/global-memories"

  cd "$proj"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --sync
  assert_success
  local before
  before="$(wc -l < "$MDCTX_CALL_LOG")"

  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --ensure
  assert_success
  [ "$(wc -l < "$MDCTX_CALL_LOG")" -eq "$before" ] \
    || fail "unexpected rebuild while the global root is missing"

  mkdir -p "$DEV_BOT_ROOT/storage/global-memories"
  run env PATH="$STUB_DIR:$PATH" bash "$TOOL" --ensure
  cd "$WORK"

  assert_success
  [ "$(wc -l < "$MDCTX_CALL_LOG")" -gt "$before" ] \
    || fail "an empty global root did not force a rebuild"
}
