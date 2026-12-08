#!/usr/bin/env bats
# =============================================================================
# src/harnesses/opencode/tests/bin_resolution_tests.bats
# Unit tests for _devbot_opencode_bin — the resolver shared by start.sh,
# _devbot_require_opencode_1x and bin/prune.sh.
#
# Validates the resolution order (OPENCODE_BIN → ~/.opencode/bin/opencode →
# PATH) and the empty answer when nothing resolves. The launch-level behaviour
# is covered in start_tests.bats; this pins the contract prune relies on.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"

  FAKE_HOME="$(mktemp -d)"
  BIN_DIR="$(mktemp -d)"
  # The resolver reads OPENCODE_BIN first: an operator's pinned binary must not
  # decide these assertions. The override test sets it explicitly.
  unset OPENCODE_BIN
}

teardown() {
  rm -rf "${FAKE_HOME}" "${BIN_DIR}"
}

# Run the resolver in a fresh shell with the fixture HOME and PATH.
_resolve() {
  HOME="${FAKE_HOME}" PATH="${BIN_DIR}:/usr/bin:/bin" \
    bash -c "source '${MODULE_DIR}/functions.sh'; _devbot_opencode_bin"
}

@test "resolves the canonical install" {
  mkdir -p "${FAKE_HOME}/.opencode/bin"
  printf '#!/bin/sh\n' > "${FAKE_HOME}/.opencode/bin/opencode"
  chmod +x "${FAKE_HOME}/.opencode/bin/opencode"

  run _resolve
  assert_success
  assert_output "${FAKE_HOME}/.opencode/bin/opencode"
}

@test "falls back to PATH when the canonical install is absent" {
  printf '#!/bin/sh\n' > "${BIN_DIR}/opencode"
  chmod +x "${BIN_DIR}/opencode"

  run _resolve
  assert_success
  assert_output "${BIN_DIR}/opencode"
}

@test "a non-executable canonical file is not a binary" {
  mkdir -p "${FAKE_HOME}/.opencode/bin"
  printf '#!/bin/sh\n' > "${FAKE_HOME}/.opencode/bin/opencode"
  printf '#!/bin/sh\n' > "${BIN_DIR}/opencode"
  chmod +x "${BIN_DIR}/opencode"

  run _resolve
  assert_success
  assert_output "${BIN_DIR}/opencode"
}

@test "OPENCODE_BIN overrides both the canonical install and PATH" {
  mkdir -p "${FAKE_HOME}/.opencode/bin"
  printf '#!/bin/sh\n' > "${FAKE_HOME}/.opencode/bin/opencode"
  chmod +x "${FAKE_HOME}/.opencode/bin/opencode"
  printf '#!/bin/sh\n' > "${BIN_DIR}/opencode"
  chmod +x "${BIN_DIR}/opencode"
  printf '#!/bin/sh\n' > "${BIN_DIR}/custom"
  chmod +x "${BIN_DIR}/custom"

  HOME="${FAKE_HOME}" PATH="${BIN_DIR}:/usr/bin:/bin" OPENCODE_BIN="${BIN_DIR}/custom" \
    run bash -c "source '${MODULE_DIR}/functions.sh'; _devbot_opencode_bin"
  assert_success
  assert_output "${BIN_DIR}/custom"
}

@test "a directory at the canonical path is not a binary" {
  # -x is true for a directory, so a stray one must not shadow PATH.
  mkdir -p "${FAKE_HOME}/.opencode/bin/opencode"
  printf '#!/bin/sh\n' > "${BIN_DIR}/opencode"
  chmod +x "${BIN_DIR}/opencode"

  run _resolve
  assert_success
  assert_output "${BIN_DIR}/opencode"
}

@test "OPENCODE_BIN pointing at a directory falls through to PATH" {
  mkdir -p "${BIN_DIR}/notabinary"
  printf '#!/bin/sh\n' > "${BIN_DIR}/opencode"
  chmod +x "${BIN_DIR}/opencode"

  HOME="${FAKE_HOME}" PATH="${BIN_DIR}:/usr/bin:/bin" OPENCODE_BIN="${BIN_DIR}/notabinary" \
    run bash -c "source '${MODULE_DIR}/functions.sh'; _devbot_opencode_bin 2>/dev/null"
  assert_success
  assert_output "${BIN_DIR}/opencode"
}

@test "returns an absolute path for a relative OPENCODE_BIN" {
  # Callers cd before invoking; a relative path would stop resolving.
  mkdir -p "${BIN_DIR}/bin"
  printf '#!/bin/sh\n' > "${BIN_DIR}/bin/opencode"
  chmod +x "${BIN_DIR}/bin/opencode"

  run bash -c "cd '${BIN_DIR}' && HOME='${FAKE_HOME}' PATH=/usr/bin:/bin \
    OPENCODE_BIN=bin/opencode bash -c \"source '${MODULE_DIR}/functions.sh'; _devbot_opencode_bin\""
  assert_success
  assert_output "${BIN_DIR}/bin/opencode"
}

@test "returns an absolute path for a relative entry in PATH" {
  mkdir -p "${BIN_DIR}/bin"
  printf '#!/bin/sh\n' > "${BIN_DIR}/bin/opencode"
  chmod +x "${BIN_DIR}/bin/opencode"

  run bash -c "cd '${BIN_DIR}' && HOME='${FAKE_HOME}' PATH=bin:/usr/bin:/bin \
    bash -c \"source '${MODULE_DIR}/functions.sh'; _devbot_opencode_bin\""
  assert_success
  assert_output "${BIN_DIR}/bin/opencode"
}

@test "prints nothing when no binary resolves" {
  run _resolve
  assert_success
  assert_output ""
}

@test "warns on stderr when OPENCODE_BIN is not executable and keeps resolving" {
  # stdout is this function's return value, so the diagnostic must not land
  # there: a caller capturing it would get the warning glued to the path.
  printf '#!/bin/sh\n' > "${BIN_DIR}/opencode"
  chmod +x "${BIN_DIR}/opencode"

  local out
  out="$(HOME="${FAKE_HOME}" PATH="${BIN_DIR}:/usr/bin:/bin" OPENCODE_BIN="${BIN_DIR}/typo" \
    bash -c "source '${MODULE_DIR}/functions.sh'; _devbot_opencode_bin" 2>/dev/null)"
  assert_equal "${out}" "${BIN_DIR}/opencode"

  local err
  err="$(HOME="${FAKE_HOME}" PATH="${BIN_DIR}:/usr/bin:/bin" OPENCODE_BIN="${BIN_DIR}/typo" \
    bash -c "source '${MODULE_DIR}/functions.sh'; _devbot_opencode_bin" 2>&1 >/dev/null)"
  [[ "${err}" == *"OPENCODE_BIN is not executable"* ]]
}
