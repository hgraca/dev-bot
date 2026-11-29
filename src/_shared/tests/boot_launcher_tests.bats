#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/boot_launcher_tests.bats
# _devbot_boot_launcher — what a bare `devbot` hands the terminal to once the
# container stack is up.
#
# devbot owns the boot, herdr owns the panes. The decision is here rather than
# inline in cmd_harness so the three bypasses can be pinned: a machine that does
# not use herdr, a request for the harness itself, and a pane herdr already
# parents (where launching herdr would recurse or steal the pane).
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  # Nested double quotes inside this substitution stop bats' gather step from
  # parsing the file at all, so the directory is resolved in two steps.
  local test_dir
  test_dir="$(dirname "${BATS_TEST_FILENAME}")"
  PROJECT_ROOT="$(cd "${test_dir}/../../.." && pwd)"
  SANDBOX="$(mktemp -d)"

  export DEV_BOT_ROOT="${SANDBOX}/root"
  mkdir -p "${DEV_BOT_ROOT}"
  export DEV_BOT_GLOBAL_CONFIG="${SANDBOX}/global.jsonc"
  printf '{}\n' >"${DEV_BOT_GLOBAL_CONFIG}"
  printf '{}\n' >"${DEV_BOT_ROOT}/.devbot.global.dist.jsonc"
  cd "${SANDBOX}" || return 1

  # A `herdr` that only has to be found, never run.
  STUB_BIN="${SANDBOX}/bin"
  mkdir -p "${STUB_BIN}"
  printf '#!/usr/bin/env bash\nexit 0\n' >"${STUB_BIN}/herdr"
  chmod +x "${STUB_BIN}/herdr"
  export HERDR_BIN_PATH="${STUB_BIN}/herdr"

  unset HERDR_ENV HERDR_PANE_ID

  # shellcheck source=../functions.sh
  source "${PROJECT_ROOT}/src/_shared/functions.sh"
}

teardown() {
  rm -rf "${SANDBOX}"
}

_herdr_module() {
  printf '{"modules": {"herdr": %s}}\n' "$1" >"${DEV_BOT_GLOBAL_CONFIG}"
}

@test "herdr takes the terminal when the module is enabled and installed" {
  _herdr_module true

  run _devbot_boot_launcher false 0

  assert_success
  assert_output "herdr"
}

@test "the harness is started when the herdr module is disabled" {
  _herdr_module false

  run _devbot_boot_launcher false 0

  assert_success
  assert_output "harness"
}

@test "the harness is started when no herdr binary resolves" {
  _herdr_module true
  HERDR_BIN_PATH="${SANDBOX}/missing/herdr"

  run _devbot_boot_launcher false 0

  assert_success
  assert_output "harness"
}

@test "inside a herdr pane the harness is started, never herdr again" {
  _herdr_module true
  export HERDR_ENV=1 HERDR_PANE_ID=pane-7

  run _devbot_boot_launcher false 0

  assert_success
  assert_output "harness"
}

@test "HERDR_ENV alone is not a pane — only the pair counts" {
  _herdr_module true
  export HERDR_ENV=1

  run _devbot_boot_launcher false 0

  assert_success
  assert_output "herdr"
}

@test "--gui asks for the harness, so it bypasses herdr" {
  _herdr_module true

  run _devbot_boot_launcher true 0

  assert_success
  assert_output "harness"
}

@test "harness arguments bypass herdr — they are not hers to read" {
  _herdr_module true

  run _devbot_boot_launcher false 2

  assert_success
  assert_output "harness"
}
