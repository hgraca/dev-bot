#!/usr/bin/env bats
# =============================================================================
# src/agentic/datasources/tests/datasources_selection_tests.bats
# _datasources_selected reads the project's governing selection through the
# shared resolver: a polyrepo session's child reads the polyrepo's list, and a
# session launched in the child keeps the child's own.
# =============================================================================

load 'datasources_test_helper'

@test "selection: a polyrepo session's child reads the polyrepo's selection" {
  local poly="${SANDBOX_DIR}/poly" child="${SANDBOX_DIR}/child"
  mkdir -p "${poly}" "${child}"
  printf '{"projects": ["%s", "%s"]}\n' "${poly}" "${child}" \
    > "${SANDBOX_DIR}/.devbot.global.jsonc"
  export DEV_BOT_GLOBAL_CONFIG="${SANDBOX_DIR}/.devbot.global.jsonc"
  unset DEV_BOT_PROJECT_ROOT DEV_BOT_SESSION_ROOT
  printf '{"workspace": {"type": "polyrepo"}, "datasources": ["db-poly"]}\n' \
    > "${poly}/.devbot.project.jsonc"
  printf '{"datasources": ["db-child"]}\n' > "${child}/.devbot.project.jsonc"

  source "${MODULE_DIR}/functions.sh"
  cd "${poly}" || return 1
  run _datasources_selected "${child}"
  assert_success
  assert_output "db-poly"

  cd "${child}" || return 1
  run _datasources_selected "${child}"
  assert_success
  assert_output "db-child"
}
