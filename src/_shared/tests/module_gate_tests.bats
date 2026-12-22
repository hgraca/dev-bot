#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/module_gate_tests.bats
# _devbot_get_disabled_modules / _devbot_get_shared_disabled_modules — the two
# questions the gate answers, and the reason they are not the same question.
#
# A project's own wiring asks "what does THIS project disable". The shared
# container stack asks something else: docker is install-level, one compose
# project serves every harness and every project, so a module has to be selected
# when ANY registered project enables it — otherwise a session in that project
# finds its service missing from a stack another project started.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  PROJECT_ROOT="$(cd "$(dirname "${BATS_TEST_FILENAME}")/../../.." && pwd)"
  SANDBOX="$(mktemp -d)"

  export DEV_BOT_ROOT="${SANDBOX}/root"
  mkdir -p "${DEV_BOT_ROOT}"
  export DEV_BOT_GLOBAL_CONFIG="${SANDBOX}/global.jsonc"
  printf '{}\n' >"${DEV_BOT_GLOBAL_CONFIG}"
  cd "${SANDBOX}" || return 1

  # shellcheck source=../functions.sh
  source "${PROJECT_ROOT}/src/_shared/functions.sh"
}

teardown() {
  rm -rf "${SANDBOX}"
}

_global() {
  printf '%s\n' "$1" >"${DEV_BOT_GLOBAL_CONFIG}"
}

# _project <dir> <json> — a project with its own modules map.
_project() {
  mkdir -p "$1"
  printf '%s\n' "$2" >"$1/.devbot.project.jsonc"
}

@test "a project may enable what the global config disables" {
  _global '{"modules": {"signoz": false}}'
  _project "${SANDBOX}/p" '{"modules": {"signoz": true}}'

  run _devbot_get_disabled_modules "${SANDBOX}/p"

  assert_success
  refute_output --partial '"signoz"'
}

@test "the shared set keeps a module another registered project enables" {
  _project "${SANDBOX}/a" '{"modules": {"signoz": true}}'
  _project "${SANDBOX}/b" '{}'
  _global "{\"modules\": {\"signoz\": false}, \"projects\": [\"${SANDBOX}/a\", \"${SANDBOX}/b\"]}"

  run _devbot_get_shared_disabled_modules "${SANDBOX}/b"

  assert_success
  refute_output --partial '"signoz"'
}

@test "the shared set still disables a module every project disables" {
  _project "${SANDBOX}/a" '{}'
  _project "${SANDBOX}/b" '{"modules": {"signoz": false}}'
  _global "{\"modules\": {\"signoz\": false}, \"projects\": [\"${SANDBOX}/a\", \"${SANDBOX}/b\"]}"

  run _devbot_get_shared_disabled_modules "${SANDBOX}/a"

  assert_success
  assert_output --partial '"signoz"'
}

@test "the shared set equals the project set when no other project is registered" {
  _global '{"modules": {"signoz": false, "litellm": false}}'
  _project "${SANDBOX}/p" '{"modules": {"signoz": true}}'

  run _devbot_get_disabled_modules "${SANDBOX}/p"
  local only_project="${output}"
  run _devbot_get_shared_disabled_modules "${SANDBOX}/p"

  assert_success
  assert_equal "${output}" "${only_project}"
}

@test "the invoking project counts even when it is not registered" {
  _global '{"modules": {"signoz": false}, "projects": []}'
  _project "${SANDBOX}/p" '{"modules": {"signoz": true}}'

  run _devbot_get_shared_disabled_modules "${SANDBOX}/p"

  assert_success
  refute_output --partial '"signoz"'
}

@test "a registered project that no longer exists is ignored, not a crash" {
  _global "{\"projects\": [\"${SANDBOX}/gone\"]}"

  run _devbot_get_shared_disabled_modules "${SANDBOX}"

  assert_success
  assert_output --partial 'opencodebase-index'
}

@test "a polyrepo session's child reads its disabled modules from the polyrepo" {
  local poly="${SANDBOX}/poly" child="${SANDBOX}/child"
  _project "${poly}" '{"workspace": {"type": "polyrepo"}, "modules": {"signoz": true}}'
  _project "${child}" '{"modules": {"signoz": false}}'
  _global "{\"projects\": [\"${poly}\", \"${child}\"]}"

  cd "${poly}"
  run _devbot_get_disabled_modules "${child}"
  assert_success
  refute_output --partial '"signoz"'

  cd "${child}"
  run _devbot_get_disabled_modules "${child}"
  assert_success
  assert_output --partial '"signoz"'
}

@test "the shared set keeps a polyrepo child's own module choice" {
  local poly="${SANDBOX}/poly" child="${SANDBOX}/child"
  _project "${poly}" '{"workspace": {"type": "polyrepo"}, "modules": {"signoz": false}}'
  _project "${child}" '{"modules": {"signoz": true}}'
  _global "{\"modules\": {\"signoz\": false}, \"projects\": [\"${poly}\", \"${child}\"]}"

  cd "${poly}"
  run _devbot_get_disabled_modules "${child}"
  assert_success
  assert_output --partial '"signoz"'

  run _devbot_get_shared_disabled_modules "${child}"
  assert_success
  refute_output --partial '"signoz"'
}

@test "a malformed harness container falls back to the global harness" {
  local poly="${SANDBOX}/poly" child="${SANDBOX}/child"
  _project "${poly}" '{"workspace": {"type": "polyrepo"}}'
  _project "${child}" '{"harness": {}}'
  _global "{\"harness\": \"claudecode\", \"projects\": [\"${poly}\", \"${child}\"]}"

  cd "${poly}"
  run _devbot_get_disabled_modules "${child}"
  assert_success
  refute_output --partial '"claudecode"'
}
