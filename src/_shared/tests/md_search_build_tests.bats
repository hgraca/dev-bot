#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/md_search_build_tests.bats
# Tests for _devbot_md_search_build — the shared md-search index builder.
#
# It runs md-search from the index directory so a stray project
# .md-search.yaml cannot alter the embedding config, creates the index parent
# directory, and propagates the engine's exit status.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  PROJECT_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SANDBOX_DIR="$(mktemp -d)"
  STUB_BIN="${SANDBOX_DIR}/bin"
  CORPUS="${SANDBOX_DIR}/corpus"
  INDEX="${SANDBOX_DIR}/nested/.md-search/index.db"
  CALL_LOG="${SANDBOX_DIR}/calls.log"
  mkdir -p "${STUB_BIN}" "${CORPUS}"

  cat > "${STUB_BIN}/md-search" <<'STUB'
#!/usr/bin/env bash
printf 'cwd=%s args=%s\n' "$PWD" "$*" >> "${MD_SEARCH_CALL_LOG}"
[[ "${MD_SEARCH_FAIL:-0}" == "1" ]] && exit 7
exit 0
STUB
  chmod +x "${STUB_BIN}/md-search"

  export MD_SEARCH_CALL_LOG="${CALL_LOG}"
  export PATH="${STUB_BIN}:${PATH}"

  # shellcheck source=../functions.sh
  source "${PROJECT_ROOT}/src/_shared/functions.sh"
}

teardown() {
  rm -rf "${SANDBOX_DIR}" 2>/dev/null || true
}

@test "_devbot_md_search_build indexes the corpus into the given db from the index dir" {
  run _devbot_md_search_build "${CORPUS}" "${INDEX}"
  assert_success
  [ -d "$(dirname "${INDEX}")" ] || fail "index parent dir not created"
  run cat "${CALL_LOG}"
  assert_success
  assert_output "cwd=$(cd "$(dirname "${INDEX}")" && pwd) args=index ${CORPUS} --db-path ${INDEX}"
}

@test "_devbot_md_search_build propagates a failing engine exit status" {
  MD_SEARCH_FAIL=1 run _devbot_md_search_build "${CORPUS}" "${INDEX}"
  assert_failure 7
}
