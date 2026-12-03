#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/mdctx_publish_tests.bats
# Tests for _devbot_mdctx_build — the atomic index publisher.
#
# mdctx truncates its -o file in place, so a build pointed at the live index
# leaves a truncated one behind when it dies. The helper builds a sibling and
# publishes it with a rename (ARC-1161).
#
# Run from project root:
#   bats src/_shared/tests/mdctx_publish_tests.bats
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../.." && pwd)"

  SANDBOX_DIR="$(mktemp -d)"
  export DEV_BOT_ROOT="${SANDBOX_DIR}"
  # shellcheck source=../functions.sh
  source "${PROJECT_ROOT}/src/_shared/functions.sh"

  CORPUS="${SANDBOX_DIR}/corpus"
  INDEX="${SANDBOX_DIR}/.mdctx/context-index.json"
  STUB_BIN="${SANDBOX_DIR}/bin"
  mkdir -p "${CORPUS}" "${STUB_BIN}"
  printf 'note\n' > "${CORPUS}/note.md"
  PREVIOUS='{"version":1,"root":"../corpus","entries":{"note.md":{}}}'
  export PREVIOUS INDEX_PATH="${INDEX}"
}

teardown() {
  rm -rf "${SANDBOX_DIR}" 2>/dev/null || true
}

# A fake mdctx that writes the index the way the real engine does: version, a
# root relative to the index file, an entries map. MDCTX_MODE picks the failure.
_stub_mdctx() {
  cat > "$STUB_BIN/mdctx" <<'STUB'
#!/usr/bin/env bash
corpus=""
out=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    build) corpus="${2:-}"; shift 2 ;;
    -o|--output) out="${2:-}"; shift 2 ;;
    *) shift ;;
  esac
done
case "${MDCTX_MODE:-ok}" in
  fail)
    printf 'half-written' > "$out"
    exit 3
    ;;
  killed)
    printf '{"version":1,"root":"../corpus","entries":{"no' > "$out"
    kill -9 $$
    ;;
esac
python3 - "$corpus" "$out" <<'PY'
import json
import os
import sys

corpus, out = sys.argv[1], sys.argv[2]
json.dump({"version": 1,
           "root": os.path.relpath(corpus, os.path.dirname(out)),
           "entries": {"note.md": {}}}, open(out, "w"))
PY
STUB
  chmod +x "$STUB_BIN/mdctx"
}

_seed_index() {
  mkdir -p "$(dirname "${INDEX}")"
  printf '%s\n' "$PREVIOUS" > "${INDEX}"
}

@test "publishes a successful build at the index path, leaving no sibling" {
  _stub_mdctx
  export PATH="$STUB_BIN:$PATH"

  run _devbot_mdctx_build "${CORPUS}" "${INDEX}"
  assert_success

  [ -f "${INDEX}" ]
  run python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["entries"].keys())' "${INDEX}"
  assert_output --partial "note.md"
  [ -z "$(compgen -G "${INDEX}.tmp*")" ] || false
}

@test "a failed build keeps the previous index and discards its sibling" {
  _stub_mdctx
  export PATH="$STUB_BIN:$PATH" MDCTX_MODE=fail
  _seed_index

  run _devbot_mdctx_build "${CORPUS}" "${INDEX}"
  assert_failure

  [ "$(cat "${INDEX}")" = "${PREVIOUS}" ]
  [ -z "$(compgen -G "${INDEX}.tmp*")" ]
}

@test "a build killed mid-write keeps the previous index intact" {
  _stub_mdctx
  export PATH="$STUB_BIN:$PATH" MDCTX_MODE=killed
  _seed_index

  run _devbot_mdctx_build "${CORPUS}" "${INDEX}"
  assert_failure

  [ "$(cat "${INDEX}")" = "${PREVIOUS}" ]
  python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "${INDEX}"
}

@test "a symlink planted at the sibling path is removed, never written through" {
  _stub_mdctx
  export PATH="$STUB_BIN:$PATH"
  local victim="${SANDBOX_DIR}/victim.txt"
  printf 'do not touch\n' > "$victim"
  mkdir -p "$(dirname "${INDEX}")"
  ln -s "$victim" "${INDEX}.tmp"

  run _devbot_mdctx_build "${CORPUS}" "${INDEX}"
  assert_success

  [ "$(cat "$victim")" = "do not touch" ]
  [ -f "${INDEX}" ]
  [ ! -L "${INDEX}" ]
}

@test "a first build with no previous index publishes without a seed" {
  _stub_mdctx
  export PATH="$STUB_BIN:$PATH"

  run _devbot_mdctx_build "${CORPUS}" "${INDEX}"
  assert_success

  [ -f "${INDEX}" ]
  [ -z "$(compgen -G "${INDEX}.tmp*")" ]
}
