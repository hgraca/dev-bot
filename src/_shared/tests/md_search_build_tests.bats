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
if [[ "${1:-}" == "--version" ]]; then
  echo "0.6.2"
  exit 0
fi
printf 'cwd=%s args=%s\n' "$PWD" "$*" >> "${MD_SEARCH_CALL_LOG}"
[[ "${MD_SEARCH_FAIL:-0}" == "1" ]] && exit 7
if [[ "${MD_SEARCH_FAIL_SEARCH:-0}" == "1" && "${1:-}" == "search" ]]; then
  echo "reranker download failed" >&2
  exit 8
fi
if [[ "${1:-}" == "search" ]]; then
  if [[ "${MD_SEARCH_EMPTY:-0}" == "1" ]]; then
    echo '{"count": 1}'
  else
    echo '{"count": 2}'
  fi
fi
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

@test "_devbot_ensure_memory_engine_binary returns when the engine binary is present" {
  run _devbot_ensure_memory_engine_binary md-search
  assert_success
}

@test "_devbot_ensure_memory_engine_binary rejects an unknown provider" {
  run _devbot_ensure_memory_engine_binary bogus
  assert_failure
}

@test "_devbot_ensure_md_search_model warms embedding and reranker models" {
  export XDG_CACHE_HOME="${SANDBOX_DIR}/warm-cache"
  : > "${CALL_LOG}"

  run _devbot_ensure_md_search_model
  assert_success
  run cat "${CALL_LOG}"
  assert_output --partial "args=index "
  assert_output --partial "warmup.db"
  assert_output --partial "args=search model warm-up --rerank"
}

@test "_devbot_ensure_md_search_model reports an embedding warm-up failure" {
  export MD_SEARCH_FAIL=1
  run _devbot_ensure_md_search_model
  assert_failure
  assert_output --partial "embedding model could not be prepared"
}

@test "_devbot_ensure_md_search_model reports a reranker warm-up failure" {
  export MD_SEARCH_FAIL_SEARCH=1
  run _devbot_ensure_md_search_model
  assert_failure
  assert_output --partial "reranker model could not be prepared"
}

@test "_devbot_ensure_md_search_model fails when rerank had too few results" {
  export MD_SEARCH_EMPTY=1
  run _devbot_ensure_md_search_model
  assert_failure
  assert_output --partial "warm-up returned 1 results"
}

@test "_devbot_md_search_version_ok requires 0.4.0 or newer" {
  local bin="${SANDBOX_DIR}/oldbin"
  mkdir -p "${bin}"
  printf '#!/usr/bin/env bash\necho "0.3.9"\n' > "${bin}/md-search"
  chmod +x "${bin}/md-search"

  run env PATH="${bin}:/usr/bin:/bin" \
    bash -c 'source "$1"; _devbot_md_search_version_ok' _ "${PROJECT_ROOT}/src/_shared/functions.sh"
  assert_failure

  printf '#!/usr/bin/env bash\necho "0.4.0"\n' > "${bin}/md-search"
  run env PATH="${bin}:/usr/bin:/bin" \
    bash -c 'source "$1"; _devbot_md_search_version_ok' _ "${PROJECT_ROOT}/src/_shared/functions.sh"
  assert_success
}

@test "_devbot_ensure_memory_engine_binary finds a binary in a known bin dir" {
  local home="${SANDBOX_DIR}/home"
  mkdir -p "${home}/.local/bin"
  printf '#!/usr/bin/env bash\nexit 0\n' > "${home}/.local/bin/mdctx"
  chmod +x "${home}/.local/bin/mdctx"

  run env HOME="${home}" PATH="${STUB_BIN}:/usr/bin:/bin" \
    bash -c 'source "$1"; _devbot_ensure_memory_engine_binary mdctx' _ "${PROJECT_ROOT}/src/_shared/functions.sh"
  assert_success
}

@test "_devbot_ensure_memory_engine_binary finds a binary under npm's configured prefix" {
  local home="${SANDBOX_DIR}/home"
  mkdir -p "${home}/npmpfx/bin"
  printf '#!/usr/bin/env bash\nexit 0\n' > "${home}/npmpfx/bin/mdctx"
  chmod +x "${home}/npmpfx/bin/mdctx"
  printf '#!/usr/bin/env bash\nif [[ "$*" == "config get prefix" ]]; then echo "%s"; fi\nexit 0\n' "${home}/npmpfx" \
    > "${STUB_BIN}/npm"
  chmod +x "${STUB_BIN}/npm"

  run env HOME="${home}" PATH="${STUB_BIN}:/usr/bin:/bin" \
    bash -c 'source "$1"; _devbot_ensure_memory_engine_binary mdctx' _ "${PROJECT_ROOT}/src/_shared/functions.sh"
  assert_success
}

@test "_devbot_ensure_bun discovers an existing Bun outside PATH" {
  local home="${SANDBOX_DIR}/bun-home"
  mkdir -p "${home}/.bun/bin"
  printf '#!/usr/bin/env bash\necho "1.3.13"\n' > "${home}/.bun/bin/bun"
  chmod +x "${home}/.bun/bin/bun"

  run env HOME="${home}" BUN_INSTALL="${home}/.bun" PATH="/usr/bin:/bin" \
    bash -c 'source "$1"; _devbot_ensure_bun && command -v bun' _ "${PROJECT_ROOT}/src/_shared/functions.sh"
  assert_success
  assert_output --partial "${home}/.bun/bin/bun"
}
