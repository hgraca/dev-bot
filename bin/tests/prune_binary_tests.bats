#!/usr/bin/env bats
# =============================================================================
# bin/tests/prune_binary_tests.bats
# Regression: the v1 prune path must resolve opencode the way the launcher does,
# not from the hardcoded ~/.opencode/bin/opencode. A Homebrew or npm -g install
# used to make every prune a silent "_warn … skipping".
#
# The sandbox carries its own copy of the shared library, so DEV_BOT_ROOT points
# at a root this test owns and no host install can satisfy the assertion.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")" && pwd)"
  PROJECT_ROOT="$(cd "${TEST_DIR}/../.." && pwd)"

  SANDBOX="$(mktemp -d)"
  FAKE_HOME="$(mktemp -d)"
  # The resolver reads OPENCODE_BIN first; an operator's pinned binary must not
  # stand in for the PATH fixture this test asserts on.
  unset OPENCODE_BIN
  BIN_DIR="${SANDBOX}/fakebin"
  PROJECT="${SANDBOX}/proj"
  CALL_LOG="${SANDBOX}/calls.log"

  mkdir -p "${SANDBOX}/bin" "${SANDBOX}/src/_shared" \
           "${SANDBOX}/src/harnesses/opencode" "${BIN_DIR}" "${PROJECT}"

  cp "${PROJECT_ROOT}/bin/prune.sh" "${SANDBOX}/bin/"
  cp "${PROJECT_ROOT}/src/_shared/functions.sh" \
     "${PROJECT_ROOT}/src/_shared/read_jsonc.py" \
     "${PROJECT_ROOT}/src/_shared/resolve_project.py" \
     "${SANDBOX}/src/_shared/"
  cp "${PROJECT_ROOT}/src/harnesses/opencode/functions.sh" \
     "${SANDBOX}/src/harnesses/opencode/"

  echo '{"harness": "opencode", "modules": {}}' > "${SANDBOX}/.devbot.global.jsonc"
  echo '{"project_name": "proj", "harness": "opencode", "devbot_dir": ".agents"}' \
    > "${PROJECT}/.devbot.project.jsonc"

  # A PATH-only opencode that records the subcommand it was given.
  cat > "${BIN_DIR}/opencode" <<EOF
#!/usr/bin/env bash
printf 'call:%s\n' "\$*" >> "${CALL_LOG}"
printf '[]\n'
EOF
  chmod +x "${BIN_DIR}/opencode"
}

teardown() {
  rm -rf "${SANDBOX}" "${FAKE_HOME}"
}

@test "prune drives an opencode resolved from PATH" {
  cd "${PROJECT}" || return 1
  HOME="${FAKE_HOME}" PATH="${BIN_DIR}:/usr/bin:/bin" \
    run bash "${SANDBOX}/bin/prune.sh"

  assert_success
  assert_output --partial "No sessions found"
  run cat "${CALL_LOG}"
  assert_output --partial "session list --format json"
}
