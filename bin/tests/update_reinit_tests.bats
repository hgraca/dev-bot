#!/usr/bin/env bats
# =============================================================================
# bin/tests/update_reinit_tests.bats
# devbot update reinits every registered project after a clean migrate +
# reconcile by delegating to `init --all`: one implementation owns the fan-out,
# the machine-wide passes and the env-var dialog. These tests pin the hand-off;
# the fan-out's own properties (default width, nesting barrier, dedupe) are
# pinned in init_parallel_tests.bats against _run_projects_parallel.
# =============================================================================

load update_helpers

setup_file() { _update_file_setup; }
setup() { _update_setup; }
teardown() { _update_teardown; }

@test "the reinit delegates to init --all at the configured width" {
  _new_sandbox "1.0.0:1.1.0"
  local p1="${SANDBOX}/p1" p2="${SANDBOX}/p2"
  mkdir -p "${p1}" "${p2}"
  cat > "${INSTALL}/.devbot.global.jsonc" <<JSONC_EOF
{
  "gpu_enabled": false,
  "version": "",
  "projects": ["${p1}", "${p2}"]
}
JSONC_EOF

  # Record argv and the environment the delegation must carry.
  export REINIT_ARGV="${SANDBOX}/argv"
  cat > "${INSTALL}/bin/init.sh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" > "${REINIT_ARGV}"
printf 'cfg=%s\n' "${DEV_BOT_GLOBAL_CONFIG}" >> "${REINIT_ARGV}"
printf 'skip=%s\n' "${SKIP_CONFIRM:-}" >> "${REINIT_ARGV}"
STUB
  export DEV_BOT_INIT_JOBS=3
  _publish_release "g.txt" "release 1.2.0" "1.2.0"

  _run_update
  unset DEV_BOT_INIT_JOBS

  [ "$UPDATE_STATUS" -eq 0 ]
  assert_equal "$(sed -n '1p' "${REINIT_ARGV}")" "--all"
  assert_equal "$(sed -n '2p' "${REINIT_ARGV}")" "-j"
  assert_equal "$(sed -n '3p' "${REINIT_ARGV}")" "3"
  assert_equal "$(sed -n '4p' "${REINIT_ARGV}")" "cfg=${INSTALL}/.devbot.global.jsonc"
  # Non-interactive: the delegated run must not stop on the env-var dialog.
  assert_equal "$(sed -n '5p' "${REINIT_ARGV}")" "skip=1"
}

@test "the reinit width falls back to the default job count" {
  _new_sandbox "1.0.0:1.1.0"
  local p1="${SANDBOX}/p1"
  mkdir -p "${p1}"
  cat > "${INSTALL}/.devbot.global.jsonc" <<JSONC_EOF
{
  "gpu_enabled": false,
  "version": "",
  "projects": ["${p1}"]
}
JSONC_EOF

  export REINIT_ARGV="${SANDBOX}/argv"
  cat > "${INSTALL}/bin/init.sh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" > "${REINIT_ARGV}"
STUB
  # A non-numeric knob is ignored, as `init --all` already does.
  export DEV_BOT_INIT_JOBS=not-a-number
  _publish_release "g.txt" "release 1.2.0" "1.2.0"

  _run_update
  unset DEV_BOT_INIT_JOBS

  [ "$UPDATE_STATUS" -eq 0 ]
  local width
  width="$(sed -n '3p' "${REINIT_ARGV}")"
  [[ "${width}" =~ ^[0-9]+$ ]]
  [ "${width}" -ge 2 ]
  [ "${width}" -le 16 ]
}

@test "a failing reinit is reported but does not abort the update" {
  _new_sandbox "1.0.0:1.1.0"
  local p1="${SANDBOX}/p1"
  mkdir -p "${p1}"
  cat > "${INSTALL}/.devbot.global.jsonc" <<JSONC_EOF
{
  "gpu_enabled": false,
  "version": "",
  "projects": ["${p1}"]
}
JSONC_EOF

  cat > "${INSTALL}/bin/init.sh" <<'STUB'
#!/usr/bin/env bash
exit 1
STUB
  _publish_release "g.txt" "release 1.2.0" "1.2.0"

  _run_update

  [ "$UPDATE_STATUS" -eq 0 ]
  [[ "${UPDATE_OUTPUT}" == *"reinit failed"* ]]
  [[ "${UPDATE_OUTPUT}" == *"Reinit :"*"FAILED"* ]]
  # The new version is still recorded; only the reinit is reported.
  grep -q '"version": "1.2.0"' "${INSTALL}/.devbot.global.jsonc"
}

@test "a serial reinit does not point at worker logs it never wrote" {
  _new_sandbox "1.0.0:1.1.0"
  local p1="${SANDBOX}/p1"
  mkdir -p "${p1}"
  cat > "${INSTALL}/.devbot.global.jsonc" <<JSONC_EOF
{
  "gpu_enabled": false,
  "version": "",
  "projects": ["${p1}"]
}
JSONC_EOF

  cat > "${INSTALL}/bin/init.sh" <<'STUB'
#!/usr/bin/env bash
exit 1
STUB
  export DEV_BOT_INIT_JOBS=1
  _publish_release "g.txt" "release 1.2.0" "1.2.0"

  _run_update
  unset DEV_BOT_INIT_JOBS

  [ "$UPDATE_STATUS" -eq 0 ]
  [[ "${UPDATE_OUTPUT}" == *"reinit failed — see the output above"* ]]
  [[ "${UPDATE_OUTPUT}" != *"storage/.init-all"* ]]
}
