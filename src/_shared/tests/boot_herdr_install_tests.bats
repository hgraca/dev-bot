#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/boot_herdr_install_tests.bats
# _devbot_install_herdr_if_wanted — herdr takes the terminal only when its
# binary resolves, so a machine that enabled the module and then booted without
# it used to start the harness silently. The boot installs it first, through the
# module's own installer, then lets the launcher hand over.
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
  mkdir -p "${DEV_BOT_ROOT}/src/tools/herdr"
  export DEV_BOT_GLOBAL_CONFIG="${SANDBOX}/global.jsonc"
  printf '{"modules": {"herdr": true}}\n' >"${DEV_BOT_GLOBAL_CONFIG}"
  printf '{}\n' >"${DEV_BOT_ROOT}/.devbot.global.dist.jsonc"

  # The module installer the helper runs. Records the call and exits with
  # INSTALL_RC (0 by default) — a test that wants a binary plants one.
  export STUB_LOG="${SANDBOX}/install.log"
  cat >"${DEV_BOT_ROOT}/src/tools/herdr/install.sh" <<EOF
#!/usr/bin/env bash
printf 'install-ran\n' >> "\${STUB_LOG}"
exit "\${INSTALL_RC:-0}"
EOF

  # The installer's landing dir, pinned: unpinned, the helper would find the
  # real ~/.local/bin/herdr on a machine that has one.
  export HERDR_INSTALL_DIR="${SANDBOX}/local-bin"
  mkdir -p "${HERDR_INSTALL_DIR}"

  # Nor is herdr anywhere else: the launcher resolves the binary by path.
  export HERDR_BIN_PATH="${SANDBOX}/no-such-herdr"
  unset HERDR_ENV HERDR_PANE_ID INSTALL_RC

  cd "${SANDBOX}" || return 1
  # shellcheck source=../functions.sh
  source "${PROJECT_ROOT}/src/_shared/functions.sh"
}

teardown() {
  rm -rf "${SANDBOX}"
}

# Run the helper in a subshell and report what it exported: the launch needs the
# resolved path, so that value is the observable, not only the install call.
_run_install() {
  run bash -c '
    source "'"${PROJECT_ROOT}"'/src/_shared/functions.sh"
    _devbot_install_herdr_if_wanted "$@"
    printf "bin=%s\n" "${HERDR_BIN_PATH:-}"
  ' _ "$@"
}

_plant_installed_binary() {
  printf '#!/usr/bin/env bash\nexit 0\n' >"${HERDR_INSTALL_DIR}/herdr"
  chmod +x "${HERDR_INSTALL_DIR}/herdr"
}

# The installer the boot runs, planting what a real one lands: only then does
# "install ran" prove the boot exported a path it had to discover.
_installer_plants_binary() {
  cat >"${DEV_BOT_ROOT}/src/tools/herdr/install.sh" <<EOF
#!/usr/bin/env bash
printf 'install-ran\n' >> "${STUB_LOG}"
cat > "${HERDR_INSTALL_DIR}/herdr" <<'SH'
#!/usr/bin/env bash
exit 0
SH
chmod +x "${HERDR_INSTALL_DIR}/herdr"
exit 0
EOF
}

@test "installs herdr when the module is enabled and the binary is missing" {
  _installer_plants_binary

  _run_install false 0

  assert_success
  assert_output --partial "bin=${HERDR_INSTALL_DIR}/herdr"
  run cat "${STUB_LOG}"
  assert_output --partial "install-ran"
}

@test "no install when the binary already sits at the landing dir, off PATH" {
  # The case the export exists for: installed, but `herdr` resolves nowhere —
  # so a boot that only asked `command -v` would download it again every time.
  _plant_installed_binary

  _run_install false 0

  assert_success
  assert_output --partial "bin=${HERDR_INSTALL_DIR}/herdr"
  [ ! -f "${STUB_LOG}" ]
}

@test "no install when the binary already resolves" {
  export HERDR_BIN_PATH="${SANDBOX}/bin/herdr"
  mkdir -p "${SANDBOX}/bin"
  _plant_installed_binary
  cp "${HERDR_INSTALL_DIR}/herdr" "${HERDR_BIN_PATH}"

  _run_install false 0

  assert_success
  assert_output --partial "bin=${HERDR_BIN_PATH}"
  [ ! -f "${STUB_LOG}" ]
}

@test "no install when the herdr module is disabled" {
  printf '{"modules": {"herdr": false}}\n' >"${DEV_BOT_GLOBAL_CONFIG}"

  _run_install false 0

  assert_success
  [ ! -f "${STUB_LOG}" ]
}

@test "no install when --gui asks for the harness" {
  _run_install true 0

  assert_success
  [ ! -f "${STUB_LOG}" ]
}

@test "no install when harness arguments ask for the harness" {
  _run_install false 2

  assert_success
  [ ! -f "${STUB_LOG}" ]
}

@test "no install inside a herdr pane — herdr is already the parent" {
  export HERDR_ENV=1 HERDR_PANE_ID=pane-3

  _run_install false 0

  assert_success
  [ ! -f "${STUB_LOG}" ]
}

@test "two starts install once — the second waits and re-checks" {
  # The installer holds the lock for a moment, the way a real download does; a
  # second boot that raced the first must find its binary instead of fetching
  # another copy over it.
  cat >"${DEV_BOT_ROOT}/src/tools/herdr/install.sh" <<EOF
#!/usr/bin/env bash
printf 'install-ran\n' >> "${STUB_LOG}"
sleep 1
cat > "${HERDR_INSTALL_DIR}/herdr" <<'SH'
#!/usr/bin/env bash
exit 0
SH
chmod +x "${HERDR_INSTALL_DIR}/herdr"
exit 0
EOF

  _run_install false 0 &
  local first=$!
  sleep 0.2
  _run_install false 0
  wait "${first}"

  assert_success
  run grep -c 'install-ran' "${STUB_LOG}"
  assert_output "1"
}

@test "no install when the install lock cannot be taken" {
  # Unserialised, two starts can download over each other and leave a partially
  # written binary: without the lock the boot leaves the install to a later one.
  : >"${DEV_BOT_ROOT}/storage"
  _installer_plants_binary

  _run_install false 0

  assert_success
  assert_output --partial "could not take its lock"
  [ ! -f "${STUB_LOG}" ]
}

@test "a failed install warns and leaves the harness in charge" {
  export INSTALL_RC=1

  _run_install false 0

  assert_success
  assert_output --partial "herdr install failed"
  assert_output --partial "bin=${SANDBOX}/no-such-herdr"
  # The name promises the composed outcome, so assert it: nothing resolved, so
  # the launcher hands the terminal to the harness.
  run _devbot_boot_launcher false 0
  assert_output "harness"
}
