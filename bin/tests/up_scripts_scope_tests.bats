#!/usr/bin/env bats
# =============================================================================
# bin/tests/up_scripts_scope_tests.bats
#
# Module scripts come in two scopes. `up-shared.sh` is machine-level: it
# converges install-wide services the compose scan cannot see (the datasources
# gateway), so it runs on every full boot — a folder that is not a project
# included. A project `up.sh` writes into the project folder (the opencode
# harness links its TUI plugin there, graphify writes its index, codebase-memory
# its logs), so it runs only for a folder that is a project.
#
# `--project-only` is the herdr pane's run: the launcher boot already did the
# machine phase, so this one converges the project scripts only — and it writes
# no stamp, because it cannot vouch for the stack.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  PROJECT_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  SANDBOX="$(mktemp -d)"
  export SANDBOX
  mkdir -p "${SANDBOX}/bin" "${SANDBOX}/src/_shared" "${SANDBOX}/bare" \
    "${SANDBOX}/mockbin" "${SANDBOX}/storage"

  # Production up.sh, trailing `main "$@"` stripped so sourcing it does nothing.
  sed '/^main "\$@"/d' "${PROJECT_ROOT}/bin/up.sh" > "${SANDBOX}/bin/up.sh"

  export STUB_LOG="${SANDBOX}/stub.log"

  # The sandbox plays the devbot root. The shared library below stands in for
  # every helper the real one provides; the functions up.sh defines itself are
  # deliberately absent, so main() runs its real phase logic.
  printf '{}\n' > "${SANDBOX}/.devbot.global.jsonc"

  # A docker that names one owned container, so _write_up_stamp has something to
  # record; every other call is a no-op.
  cat > "${SANDBOX}/mockbin/docker" <<'MOCK'
#!/usr/bin/env bash
if [[ "$1" == "ps" ]]; then
  echo dev-bot-mdctx-mcp
fi
exit 0
MOCK
  chmod +x "${SANDBOX}/mockbin/docker"
  export PATH="${SANDBOX}/mockbin:${PATH}"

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
_fmt_duration() { echo 0s; }
TEXT_BOLD=''
TEXT_BLUE=''
TEXT_CLEAR=''
TEXT_DIM=''
TEXT_GREEN=''
TEXT_ORANGE=''
TEXT_RED=''
TEXT_YELLOW=''
_devbot_is_true() { return 1; }
_has_docker_gpu() { return 1; }
_devbot_load_env_file() { true; }
_devbot_get_disabled_modules() { printf '[]\n'; }
_devbot_get_shared_disabled_modules() { printf '[]\n'; }
_devbot_codebase_memory_root() { printf '/home/probe\n'; }
_devbot_playwright_root() { printf '/home/probe\n'; }
_devbot_export_playwright_root() { export PLAYWRIGHT_ROOT=/home/probe; }
_devbot_warn_codebase_memory_scope() { true; }
_devbot_wiring_sha() { printf 'sha-1\n'; }
_devbot_config_changed() { return 0; }
_devbot_rebuild_external_module_config() { true; }
# MOCK_FAIL names the phase whose script exits non-zero: none | machine | project.
_run_service_scripts() {
  printf 'scripts: %s\n' "$*" >> "${STUB_LOG}"
  case "${MOCK_FAIL:-none}:$*" in
    machine:--shared*) MODULE_SCRIPT_FAILED=1 ;;
    project:up.sh*) MODULE_SCRIPT_FAILED=1 ;;
    *) MODULE_SCRIPT_FAILED=0 ;;
  esac
  export MODULE_SCRIPT_FAILED
}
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

# The stamp files this project's starts record.
_stamps() {
  find "${SANDBOX}/storage/run/up" -name '*.stamp' 2>/dev/null
}

# Record a completed start for $1, the way a full boot does.
_seed_stamp() {
  PROJECT="$1" STUB_LOG="${STUB_LOG}" PATH="${PATH}" bash -c '
    cd "$SANDBOX" || exit 1
    set -- "$PROJECT"
    source ./bin/up.sh
    _write_up_stamp
  ' || true
}

@test "a folder that is not a project runs only the machine-level up scripts" {
  run _sandbox_bash '_run_up_scripts' "${SANDBOX}/bare"

  assert_success
  run cat "${STUB_LOG}"
  # A launch outside every project still owes the stack it is about to hand to
  # herdr, and the datasources gateway is started by a module script.
  assert_output --partial "scripts: --shared up-shared.sh ${SANDBOX}/bare"
  refute_output --partial "scripts: up.sh"
  assert_output --partial "skip: no project here"
}

@test "a project runs the machine-level scripts, then its own" {
  run _sandbox_bash '_run_up_scripts' "${SANDBOX}"

  assert_success
  run cat "${STUB_LOG}"
  assert_line --index 0 --partial "scripts: --shared up-shared.sh ${SANDBOX}"
  assert_line --index 1 --partial "scripts: up.sh ${SANDBOX}"
  refute_output --partial "no project here"
}

@test "a full run records the stamp it earned" {
  run _sandbox_bash 'main' "${SANDBOX}"

  assert_success
  [ -n "$(_stamps)" ]
}

@test "a machine-phase failure stops the stamp (a clean project phase must not erase it)" {
  # `_run_service_scripts` republishes MODULE_SCRIPT_FAILED per call; without
  # carrying it over, a clean project phase would let _record_start vouch for a
  # boot whose stack never converged.
  run _sandbox_bash 'MOCK_FAIL=machine main' "${SANDBOX}"

  assert_success
  [ -z "$(_stamps)" ]
}

@test "a project-only run converges the project scripts and writes no stamp" {
  run _sandbox_bash 'UP_PROJECT_ONLY=1 main' "${SANDBOX}"

  assert_success
  run cat "${STUB_LOG}"
  refute_output --partial "scripts: --shared"
  assert_output --partial "scripts: up.sh ${SANDBOX}"
  [ -z "$(_stamps)" ]
}

@test "a project-only run leaves the launcher's stamp untouched" {
  _seed_stamp "${SANDBOX}"
  [ -n "$(_stamps)" ]
  local before
  before="$(cat "$(_stamps)")"

  run _sandbox_bash 'UP_PROJECT_ONLY=1 main' "${SANDBOX}"

  assert_success
  [ "$(cat "$(_stamps)")" = "${before}" ]
}

@test "a failed project-only run clears the stamp it cannot vouch for" {
  _seed_stamp "${SANDBOX}"
  [ -n "$(_stamps)" ]

  run _sandbox_bash 'UP_PROJECT_ONLY=1 MOCK_FAIL=project main' "${SANDBOX}"

  assert_success
  [ -z "$(_stamps)" ]
}
