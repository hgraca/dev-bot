#!/usr/bin/env bats
# =============================================================================
# bin/tests/up_scripts_scope_tests.bats
#
# A module `up.sh` is project-scoped: it receives PROJECT_DIR and writes into it
# (the opencode harness links its TUI plugin there, graphify writes its index,
# codebase-memory its logs). A bare `devbot` may hand the terminal to herdr from
# ANY folder, so up.sh must not run those scripts for a folder that is not a
# project — it would write into wherever devbot happened to start.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  PROJECT_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  SANDBOX="$(mktemp -d)"
  export SANDBOX
  mkdir -p "${SANDBOX}/bin" "${SANDBOX}/src/_shared" "${SANDBOX}/bare"

  # Production up.sh, trailing `main "$@"` stripped so sourcing it does nothing.
  sed '/^main "\$@"/d' "${PROJECT_ROOT}/bin/up.sh" > "${SANDBOX}/bin/up.sh"

  export STUB_LOG="${SANDBOX}/stub.log"

  # Everything up.sh calls on the way in is a no-op or a log line; only the two
  # things under test are observable — the skip and the module script run.
  cat > "${SANDBOX}/src/_shared/functions.sh" <<'STUB'
#!/usr/bin/env bash
_header_1() { true; }
_header_2() { true; }
_info() { true; }
_ok() { true; }
_skip() { printf 'skip: %s\n' "$*" >> "${STUB_LOG}"; }
_warn() { true; }
_log() { true; }
_error() { echo "ERROR: $*" >&2; }
_fatal() { echo "FATAL: $*" >&2; exit 1; }
_devbot_codebase_memory_root() { echo "$HOME"; }
_devbot_get_disabled_modules() { printf '[]\n'; }
_run_service_scripts() { printf 'scripts: %s\n' "$*" >> "${STUB_LOG}"; }
STUB

  printf '{"project_name": "p"}\n' > "${SANDBOX}/.devbot.project.jsonc"
}

teardown() {
  rm -rf "${SANDBOX}"
}

# Source the sandbox up.sh with $PROJECT as its project dir, then run the
# snippet. Passing the dir as the script's $1 is how `devbot` calls it.
_sandbox_bash() {
  local snippet="$1" project="$2"
  PROJECT="$project" SNIPPET="$snippet" bash -c '
    cd "$SANDBOX" || exit 1
    set -- "$PROJECT"
    source ./bin/up.sh
    eval "$SNIPPET"
  '
}

@test "a folder that is not a project runs no module up scripts" {
  run _sandbox_bash '_run_up_scripts' "${SANDBOX}/bare"

  assert_success
  [[ ! -f "${STUB_LOG}" ]] || { run cat "${STUB_LOG}"; refute_output --partial "scripts:"; }
  run cat "${STUB_LOG}"
  assert_output --partial "skip: no project here"
}

@test "a project runs its module up scripts" {
  run _sandbox_bash '_run_up_scripts' "${SANDBOX}"

  assert_success
  run cat "${STUB_LOG}"
  assert_output --partial "scripts: up.sh ${SANDBOX}"
  refute_output --partial "no project here"
}
