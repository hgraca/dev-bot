#!/usr/bin/env bats
# =============================================================================
# bin/tests/cmd_harness_tests.bats
# Tests for cmd_harness (bin/devbot) harness-arg passthrough: `devbot ... --
# arg-X` must forward only the tail after the first `--` to the harness
# start.sh; no `--` → all args forward. cmd_harness runs the REAL helper
# functions from src/_shared/functions.sh against a sandboxed DEV_BOT_ROOT
# whose up.sh / reinit.sh / harness start.sh are stubs (the real up.sh would
# hit docker).
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../.." && pwd)"

  SANDBOX="$(mktemp -d)"
  mkdir -p "${SANDBOX}/bin" "${SANDBOX}/src/_shared" \
    "${SANDBOX}/src/harnesses/opencode" "${SANDBOX}/src/harnesses/claudecode"

  # Real helpers — cmd_harness depends on _devbot_get_harness /
  # _devbot_auto_reinit_if_config_changed / _devbot_passthrough_args.
  cp "${PROJECT_ROOT}/src/_shared/functions.sh" "${SANDBOX}/src/_shared/functions.sh"
  cp "${PROJECT_ROOT}/src/_shared/read_jsonc.py" "${SANDBOX}/src/_shared/read_jsonc.py"
  # resolve_project.py is the single implementation of the project-first
  # config precedence, and _devbot_get_config delegates to it.
  cp "${PROJECT_ROOT}/src/_shared/resolve_project.py" "${SANDBOX}/src/_shared/resolve_project.py"
  # The module gate lives beside the library too; without it every gate answers
  # "[]" and the launcher reads herdr as enabled.
  cp "${PROJECT_ROOT}/src/_shared/module_gate.py" "${SANDBOX}/src/_shared/module_gate.py"

  # bin/devbot without the `main "$@"` tail — sourced so cmd_harness is
  # callable directly (same pattern as init_tests.bats).
  sed '/^main "\$@"/d' "${PROJECT_ROOT}/bin/devbot" > "${SANDBOX}/bin/devbot"

  # Stub up.sh — the real one starts docker services. Also records whether a
  # session file already exists at up-time (proves register runs BEFORE up), and
  # answers the `--is-up` probe the start runs first: UP_CHECK_RC (default 1,
  # "not up") so every other test still sees the normal start. A herdr pane
  # asks `--stack-up` instead — the install-level half, no stamp — answered by
  # UP_STACK_CHECK_RC (default 1, "the launcher's stack is gone").
  cat > "${SANDBOX}/bin/up.sh" <<EOF
#!/usr/bin/env bash
if [[ "\${1:-}" == "--is-up" ]]; then
  local_files="\$(find "${SANDBOX}/storage/run/sessions" -maxdepth 1 -name 'session-*' 2>/dev/null | wc -l | tr -d ' ')"
  printf 'check-called %s\n' "\${2:-}" > "${SANDBOX}/check.log"
  printf 'sessions-at-check=%s\n' "\${local_files}" >> "${SANDBOX}/check.log"
  exit "\${UP_CHECK_RC:-1}"
fi
if [[ "\${1:-}" == "--stack-up" ]]; then
  printf 'stack-check-called %s\n' "\${2:-}" > "${SANDBOX}/stack-check.log"
  exit "\${UP_STACK_CHECK_RC:-1}"
fi
printf '%s\n' "\$*" > "${SANDBOX}/up-args.log"
echo "up-called"
local_files="\$(find "${SANDBOX}/storage/run/sessions" -maxdepth 1 -name 'session-*' 2>/dev/null | wc -l | tr -d ' ')"
echo "sessions-at-up=\${local_files}" >> "${SANDBOX}/up.log"
exit "\${UP_RC:-0}"
EOF
  chmod +x "${SANDBOX}/bin/up.sh"

  # Stub down.sh — the session registry's last-exit teardown delegates here.
  cat > "${SANDBOX}/bin/down.sh" <<EOF
#!/usr/bin/env bash
echo "down-called" >> "${SANDBOX}/down.log"
exit 0
EOF
  chmod +x "${SANDBOX}/bin/down.sh"

  # Mock docker so _devbot_session_teardown's \`docker info\` guard passes.
  mkdir -p "${SANDBOX}/mockbin"
  cat > "${SANDBOX}/mockbin/docker" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
  chmod +x "${SANDBOX}/mockbin/docker"
  export PATH="${SANDBOX}/mockbin:${PATH}"

  # Stub reinit.sh — the real one runs reset+init (a mutation the audit forbids
  # and a heavy flow for a wiring test). Records the invocation; refreshes the
  # .sha baselines the way a real reinit does (it ends by running init.sh,
  # which writes them), so a second cmd_harness call would no-op. Runs from
  # the project dir (cmd_harness cd's there before invoking it), so $(pwd) is
  # the project and DEV_BOT_ROOT is the sandbox.
  cat > "${SANDBOX}/bin/reinit.sh" <<'REINIT_EOF'
#!/usr/bin/env bash
source "${DEV_BOT_ROOT}/src/_shared/functions.sh"
echo "reinit-called $(pwd)" >> "${DEV_BOT_ROOT}/reinit.log"
_devbot_write_config_sha "$(pwd)"
exit 0
REINIT_EOF
  chmod +x "${SANDBOX}/bin/reinit.sh"

  # Stub update.sh — the real one hits the network. Records the auto-update
  # invocation; exits with UPDATE_RC (default 0).
  cat > "${SANDBOX}/bin/update.sh" <<EOF
#!/usr/bin/env bash
echo "update-called \$*" >> "${SANDBOX}/update.log"
exit "\${UPDATE_RC:-0}"
EOF
  chmod +x "${SANDBOX}/bin/update.sh"

  # Stub harness start.sh — mirrors the real one: shifts off the project
  # dir (its first arg) and records the harness argv it received.
  cat > "${SANDBOX}/src/harnesses/opencode/start.sh" <<EOF
#!/usr/bin/env bash
shift || true
printf '%s\n' "start-opencode" "\$@" > "${SANDBOX}/start-args.log"
echo "gui=\${DEV_BOT_GUI:-unset}" > "${SANDBOX}/start-env.log"
exit 0
EOF
  chmod +x "${SANDBOX}/src/harnesses/opencode/start.sh"
  cat > "${SANDBOX}/src/harnesses/claudecode/start.sh" <<EOF
#!/usr/bin/env bash
shift || true
printf '%s\n' "start-claudecode" "\$@" > "${SANDBOX}/start-args.log"
echo "gui=\${DEV_BOT_GUI:-unset}" > "${SANDBOX}/start-env.log"
exit 0
EOF
  chmod +x "${SANDBOX}/src/harnesses/claudecode/start.sh"

  # Global config with auto_update off (these are wiring tests, not update
  # tests) + a matching per-project wiring baseline → auto-reinit no-ops.
  echo '{"auto_update": false}' > "${SANDBOX}/.devbot.global.jsonc"

  # Project dir: opencode harness chosen explicitly.
  PROJECT="$(mktemp -d)"
  echo '{"harness": "opencode"}' > "${PROJECT}/.devbot.project.jsonc"

  # The launcher decides from the MACHINE, not from this sandbox: a developer
  # with herdr installed would otherwise have `devbot` hand the terminal to a
  # real TUI and no harness start would ever run here. Pin both inputs; the
  # herdr branch is driven explicitly by the test that wants it.
  export HERDR_BIN_PATH="${SANDBOX}/no-such-herdr"
  unset HERDR_ENV HERDR_PANE_ID

  # A boot with the module enabled and no binary installs herdr, so the sandbox
  # needs the installer target: it records the call and plants nothing, leaving
  # the harness path every other test asserts on. The landing dir is pinned so a
  # real ~/.local/bin/herdr cannot leak into the decision.
  mkdir -p "${SANDBOX}/src/tools/herdr" "${SANDBOX}/local-bin"
  export HERDR_INSTALL_DIR="${SANDBOX}/local-bin"
  cat >"${SANDBOX}/src/tools/herdr/install.sh" <<EOF
#!/usr/bin/env bash
printf 'install-ran\n' >> "${SANDBOX}/herdr-install.log"
exit 0
EOF

  _write_baseline
}

teardown() {
  # A --gui devbot that failed to stop must not outlive the test.
  [[ -n "${GUI_DEVBOT_PID:-}" ]] && kill -KILL "${GUI_DEVBOT_PID}" 2>/dev/null || true
  rm -rf "${SANDBOX}" "${PROJECT}" 2>/dev/null || true
}

# Refresh the per-project combined wiring baseline (what init.sh writes).
_write_baseline() {
  python3 - "${SANDBOX}/.devbot.global.jsonc" "${PROJECT}/.devbot.project.jsonc" \
    > "${PROJECT}/.devbot.project.sha" <<'PY'
import hashlib
import sys

h = hashlib.sha256()
for i, path in enumerate(sys.argv[1:]):
    if i:
        h.update(b"\0")
    h.update(open(path, "rb").read())
print(h.hexdigest())
PY
}

# Source the sandboxed devbot and run cmd_harness from the project dir.
_run_cmd_harness() {
  cd "${PROJECT}"
  DEV_BOT_ROOT="${SANDBOX}" run bash -c "
    source '${SANDBOX}/bin/devbot'
    cmd_harness \"\$@\"
  " _ "$@"
  cd "${PROJECT_ROOT}"
}

@test "cmd_harness reports a failed up instead of exiting silently" {
  # The EXIT trap tears the containers down and suppresses its own message on a
  # failed start, so without this line the user sees the teardown and nothing
  # about the cause.
  export UP_RC=3
  rm -f "${SANDBOX}/start-args.log"

  _run_cmd_harness

  unset UP_RC
  assert_failure 3
  assert_output --partial "devbot up failed (exit 3)"
  assert_output --partial "torn down on exit"
  [ ! -f "${SANDBOX}/start-args.log" ]
}

# ── --is-up: skip the up sequence on a warm machine ───────────────────────────

@test "cmd_harness skips up when every service the project needs is running" {
  export UP_CHECK_RC=0
  rm -f "${SANDBOX}/start-args.log" "${SANDBOX}/up.log" "${SANDBOX}/check.log"

  _run_cmd_harness

  unset UP_CHECK_RC
  assert_success
  assert_output --partial "devbot services already running"
  refute_output --partial "up-called"
  [ ! -f "${SANDBOX}/up.log" ]
  run cat "${SANDBOX}/check.log"
  assert_line --index 0 --partial "check-called"
  assert_line --index 0 --partial "$(basename "${PROJECT}")"
  # Registered before the probe, so a concurrent teardown cannot race it.
  assert_line --index 1 "sessions-at-check=1"
  run cat "${SANDBOX}/start-args.log"
  assert_line --index 0 "start-opencode"
}

@test "cmd_harness runs up when the services are not up yet" {
  rm -f "${SANDBOX}/start-args.log" "${SANDBOX}/up.log" "${SANDBOX}/check.log" "${SANDBOX}/up-args.log"

  _run_cmd_harness

  assert_success
  assert_output --partial "up-called"
  refute_output --partial "devbot services already running"
  run cat "${SANDBOX}/up.log"
  assert_output "sessions-at-up=1"
  # --if-needed: the up re-probes under the install lock, so a start that
  # overlapped another one skips instead of running a second sequence.
  run cat "${SANDBOX}/up-args.log"
  assert_output --partial "--if-needed"
  assert_output --partial "${PROJECT}"
}

# ── The launcher wiring: cmd_harness, not just the decision ───────────────────
# _devbot_boot_launcher deciding "herdr" is worth nothing if cmd_harness ignores
# the answer — this is the test that fails when the branch is deleted.

@test "cmd_harness hands the terminal to herdr once the stack is up" {
  local stub="${SANDBOX}/stub-herdr"
  printf '#!/usr/bin/env bash\nprintf "herdr-ran\\n" > "%s/herdr.log"\n' "${SANDBOX}" >"${stub}"
  chmod +x "${stub}"
  export HERDR_BIN_PATH="${stub}"
  rm -f "${SANDBOX}/herdr.log" "${SANDBOX}/start-args.log"

  _run_cmd_harness

  assert_success
  run cat "${SANDBOX}/herdr.log"
  assert_output "herdr-ran"
  # herdr owns the panes: the harness start belongs to it, not to this process.
  [ ! -f "${SANDBOX}/start-args.log" ]
}

@test "cmd_harness starts the harness itself inside a herdr pane" {
  local stub="${SANDBOX}/stub-herdr"
  printf '#!/usr/bin/env bash\nprintf "herdr-ran\\n" > "%s/herdr.log"\n' "${SANDBOX}" >"${stub}"
  chmod +x "${stub}"
  export HERDR_BIN_PATH="${stub}" HERDR_ENV=1 HERDR_PANE_ID=pane-3
  export UP_STACK_CHECK_RC=0
  rm -f "${SANDBOX}/herdr.log" "${SANDBOX}/start-args.log"

  _run_cmd_harness

  unset UP_STACK_CHECK_RC
  assert_success
  run cat "${SANDBOX}/start-args.log"
  assert_line --index 0 "start-opencode"
  [ ! -f "${SANDBOX}/herdr.log" ]
}

@test "a herdr pane converges only the project scripts — the stack is the launcher's" {
  # ADR 20261129190800: devbot owns the boot, herdr owns the panes. The pane
  # start must not re-run the stack; it converges what is project-scoped, and a
  # folder that is not a project never reaches here (cmd_harness refuses it).
  local stub="${SANDBOX}/stub-herdr"
  printf '#!/usr/bin/env bash\nexit 0\n' >"${stub}"
  chmod +x "${stub}"
  export HERDR_BIN_PATH="${stub}" HERDR_ENV=1 HERDR_PANE_ID=pane-3
  export UP_STACK_CHECK_RC=0
  rm -f "${SANDBOX}/up-args.log" "${SANDBOX}/check.log" "${SANDBOX}/stack-check.log" \
    "${SANDBOX}/start-args.log"

  _run_cmd_harness

  unset UP_STACK_CHECK_RC
  assert_success
  assert_output --partial "stack already up"
  run cat "${SANDBOX}/up-args.log"
  assert_output --partial "--project-only"
  assert_output --partial "${PROJECT}"
  # Never the stack sequence, and never the per-project skip probe: a pane's
  # project may never have completed a start of its own.
  refute_output --partial "--if-needed"
  [ ! -f "${SANDBOX}/check.log" ]
  run cat "${SANDBOX}/stack-check.log"
  assert_output --partial "${PROJECT}"
  run cat "${SANDBOX}/start-args.log"
  assert_line --index 0 "start-opencode"
}

@test "a herdr pane boots the stack itself when the launcher's stack is gone" {
  # The skip rests on the launcher having brought the stack up. When that is no
  # longer true the pane is the only thing left that can boot it.
  local stub="${SANDBOX}/stub-herdr"
  printf '#!/usr/bin/env bash\nexit 0\n' >"${stub}"
  chmod +x "${stub}"
  export HERDR_BIN_PATH="${stub}" HERDR_ENV=1 HERDR_PANE_ID=pane-3 UP_STACK_CHECK_RC=1
  rm -f "${SANDBOX}/up-args.log" "${SANDBOX}/start-args.log"

  _run_cmd_harness

  unset UP_STACK_CHECK_RC
  assert_success
  run cat "${SANDBOX}/up-args.log"
  assert_output --partial "--if-needed"
  refute_output --partial "--project-only"
  run cat "${SANDBOX}/start-args.log"
  assert_line --index 0 "start-opencode"
}

@test "cmd_harness forwards all args unchanged when no -- is present" {
  rm -f "${SANDBOX}/start-args.log"
  _run_cmd_harness -c "two words"
  assert_success
  assert_output --partial "up-called"
  run cat "${SANDBOX}/start-args.log"
  assert_line --index 0 "start-opencode"
  assert_line --index 1 "-c"
  assert_line --index 2 "two words"
}

@test "cmd_harness forwards only the tail after -- to the harness" {
  rm -f "${SANDBOX}/start-args.log"
  _run_cmd_harness run "task" -- -c "two words"
  assert_success
  run cat "${SANDBOX}/start-args.log"
  assert_line --index 0 "start-opencode"
  assert_line --index 1 "-c"
  assert_line --index 2 "two words"
  # The pre-`--` tokens (run, task) are devbot's own — never reach start.sh.
  refute_line "run"
  refute_line "task"
}

@test "cmd_harness forwards --help after a leading -- to the harness" {
  rm -f "${SANDBOX}/start-args.log"
  _run_cmd_harness -- --help
  assert_success
  run cat "${SANDBOX}/start-args.log"
  assert_line --index 0 "start-opencode"
  assert_line --index 1 "--help"
}

@test "cmd_harness sends no harness args for a bare --" {
  rm -f "${SANDBOX}/start-args.log"
  _run_cmd_harness --
  assert_success
  run cat "${SANDBOX}/start-args.log"
  assert_line --index 0 "start-opencode"
  # No further lines — empty harness argv.
  [ "$(wc -l < "${SANDBOX}/start-args.log")" -eq 1 ]
}

# ── --gui: open the desktop app instead of the harness CLI ────────────────────

@test "cmd_harness --gui is consumed and signals GUI mode to start.sh" {
  rm -f "${SANDBOX}/start-args.log" "${SANDBOX}/start-env.log"
  _run_cmd_harness --gui
  assert_success
  assert_output --partial "up-called"
  run cat "${SANDBOX}/start-args.log"
  assert_line --index 0 "start-opencode"
  # --gui is devbot's own flag — the harness never sees it.
  refute_line "--gui"
  [ "$(wc -l < "${SANDBOX}/start-args.log")" -eq 1 ]
  run cat "${SANDBOX}/start-env.log"
  assert_output "gui=1"
}

@test "cmd_harness --gui routes to the claudecode harness when configured" {
  echo '{"harness": "claudecode"}' > "${PROJECT}/.devbot.project.jsonc"
  _write_baseline
  rm -f "${SANDBOX}/start-args.log" "${SANDBOX}/start-env.log"
  _run_cmd_harness --gui
  assert_success
  run cat "${SANDBOX}/start-args.log"
  assert_line --index 0 "start-claudecode"
  run cat "${SANDBOX}/start-env.log"
  assert_output "gui=1"
}

@test "cmd_harness without --gui leaves GUI mode off, even if DEV_BOT_GUI is already set" {
  rm -f "${SANDBOX}/start-env.log"
  DEV_BOT_GUI=1 _run_cmd_harness
  assert_success
  run cat "${SANDBOX}/start-env.log"
  assert_output "gui=unset"
}

@test "cmd_harness --gui with harness args is refused before anything starts" {
  rm -f "${SANDBOX}/start-args.log" "${SANDBOX}/up.log"
  _run_cmd_harness --gui -- -c "msg"
  assert_failure
  assert_output --partial "harness arguments are not supported"
  # Refused up front: no docker services started, no harness launched.
  refute_output --partial "up-called"
  [ ! -f "${SANDBOX}/start-args.log" ]
  [ ! -f "${SANDBOX}/up.log" ]
}

@test "cmd_harness --gui refuses unforwardable flags rather than dropping them" {
  rm -f "${SANDBOX}/start-args.log"
  _run_cmd_harness --gui -c
  assert_failure
  assert_output --partial "harness arguments are not supported"
  [ ! -f "${SANDBOX}/start-args.log" ]
}

@test "cmd_harness --gui with a bare -- is allowed (empty harness tail)" {
  rm -f "${SANDBOX}/start-env.log"
  _run_cmd_harness --gui --
  assert_success
  run cat "${SANDBOX}/start-env.log"
  assert_output "gui=1"
}

@test "cmd_harness treats --gui after the -- separator as a literal harness arg" {
  rm -f "${SANDBOX}/start-args.log" "${SANDBOX}/start-env.log"
  _run_cmd_harness -- --gui
  assert_success
  run cat "${SANDBOX}/start-args.log"
  assert_line --index 1 "--gui"
  run cat "${SANDBOX}/start-env.log"
  assert_output "gui=unset"
}

# A --gui start.sh holds after opening the app (see _devbot_launch_gui) and only
# stops on a signal delivered to ITS OWN process. A bare `kill -TERM <devbot>`
# is not delivered to a foreground child, so cmd_harness must forward it —
# these tests signal devbot's PID alone, exactly like `kill <pid>` from another
# terminal. The stub mirrors the real hold loop.

_start_gui_holding() {
  rm -f "${SANDBOX}/down.log" "${SANDBOX}/holding"
  cat > "${SANDBOX}/src/harnesses/opencode/start.sh" <<EOF
#!/usr/bin/env bash
touch "${SANDBOX}/holding"
stop=0
trap 'stop=1' INT TERM
while [[ "\${stop}" -eq 0 ]]; do sleep 1; done
exit 0
EOF
  chmod +x "${SANDBOX}/src/harnesses/opencode/start.sh"

  # `exec` so $! is the devbot shell itself, not a wrapper subshell.
  ( cd "${PROJECT}" && exec env DEV_BOT_ROOT="${SANDBOX}" "${BASH}" -c "
      source '${SANDBOX}/bin/devbot'
      cmd_harness --gui
    " ) >/dev/null 2>&1 &
  GUI_DEVBOT_PID=$!

  local i
  for i in $(seq 1 100); do
    [[ -f "${SANDBOX}/holding" ]] && return 0
    sleep 0.1
  done
  kill -KILL "${GUI_DEVBOT_PID}" 2>/dev/null || true
  return 1
}

# Wait up to ~8s for GUI_DEVBOT_PID to exit; kill it and fail when it does not,
# so a regression cannot hang the suite. Sets GUI_STATUS.
_wait_gui_exit() {
  local i
  for i in $(seq 1 80); do
    kill -0 "${GUI_DEVBOT_PID}" 2>/dev/null || { GUI_STATUS=0; wait "${GUI_DEVBOT_PID}" || GUI_STATUS=$?; return 0; }
    sleep 0.1
  done
  kill -KILL "${GUI_DEVBOT_PID}" 2>/dev/null || true
  return 1
}

@test "cmd_harness --gui: a direct TERM to devbot ends the hold and releases the session" {
  _start_gui_holding
  kill -TERM "${GUI_DEVBOT_PID}"
  _wait_gui_exit
  # The hold stopped on request, so this is a clean exit — not 143.
  [ "${GUI_STATUS}" -eq 0 ]
  [ -f "${SANDBOX}/down.log" ]
  run cat "${SANDBOX}/down.log"
  assert_output "down-called"
}

# There is deliberately no "direct INT" test: a process started in the
# background of a non-interactive shell (which is what a test must do to signal
# it) has SIGINT ignored from the start, and bash cannot trap a signal that was
# ignored on entry. A real Ctrl-C reaches a foreground devbot, and the INT trap
# is the same one TERM exercises above.

@test "cmd_harness --gui: leaves no hold process behind after TERM" {
  _start_gui_holding
  local hold_pid
  hold_pid="$(pgrep -P "${GUI_DEVBOT_PID}" | head -1)"
  [ -n "${hold_pid}" ]
  kill -TERM "${GUI_DEVBOT_PID}"
  _wait_gui_exit
  sleep 1.5
  ! kill -0 "${hold_pid}" 2>/dev/null
}

# ── cmd_models: routes through _devbot_ollama_exec (boot→operate→down) ─────
# _devbot_ollama_exec itself is unit-tested in ollama_exec_tests.bats; here we
# stub it to record argv and assert cmd_models dispatches pull/list-local/
# remove to it with the right ollama subcommand. list-remote stays non-booting
# (registry browsing — its local-cache reference line degrades to "(none)").

_run_cmd_models() {
  DEV_BOT_ROOT="${SANDBOX}" run bash -c "
    source '${SANDBOX}/bin/devbot'
    _devbot_ollama_exec() { printf 'exec:%s\n' \"\$*\" > '${SANDBOX}/models-calls.log'; }
    cmd_models \"\$@\"
  " _ "$@"
}

@test "cmd_models pull routes to _devbot_ollama_exec pull" {
  rm -f "${SANDBOX}/models-calls.log"
  _run_cmd_models pull llama3.2:3b
  assert_success
  run cat "${SANDBOX}/models-calls.log"
  assert_output "exec:pull llama3.2:3b"
}

@test "cmd_models list-local routes to _devbot_ollama_exec list" {
  rm -f "${SANDBOX}/models-calls.log"
  _run_cmd_models list-local
  assert_success
  run cat "${SANDBOX}/models-calls.log"
  assert_output "exec:list"
}

@test "cmd_models remove routes to _devbot_ollama_exec rm" {
  rm -f "${SANDBOX}/models-calls.log"
  _run_cmd_models remove llama3.2:3b
  assert_success
  run cat "${SANDBOX}/models-calls.log"
  assert_output "exec:rm llama3.2:3b"
}

@test "cmd_harness runs reinit before up when the project config changed (stale baseline)" {
  rm -f "${SANDBOX}/reinit.log" "${SANDBOX}/start-args.log"
  # Make the project config differ from its stored .sha → auto-reinit fires.
  echo '{"harness": "opencode", "project_name": "edited"}' > "${PROJECT}/.devbot.project.jsonc"

  _run_cmd_harness -c "two words"
  # Copy status/output BEFORE any later `run` overwrites them.
  local harness_status="${status}" harness_output="${output}"
  assert_success
  # reinit ran BEFORE up.sh (the whole point of gap 1).
  run cat "${SANDBOX}/reinit.log"
  assert_output "reinit-called ${PROJECT}"
  # And up still ran afterwards, then start.sh got the passthrough args.
  [[ "${harness_output}" == *"up-called"* ]]
  run cat "${SANDBOX}/start-args.log"
  assert_line --index 0 "start-opencode"
  assert_line --index 1 "-c"
  assert_line --index 2 "two words"
}

@test "cmd_harness reinits at most once — a refreshed baseline no-ops the next start" {
  rm -f "${SANDBOX}/reinit.log" "${SANDBOX}/start-args.log"
  echo '{"harness": "opencode", "project_name": "edited"}' > "${PROJECT}/.devbot.project.jsonc"

  # First start: stale → reinit fires and refreshes baselines.
  _run_cmd_harness
  assert_success
  run cat "${SANDBOX}/reinit.log"
  assert_output --partial "reinit-called"

  # Second start: baselines now match → no second reinit.
  rm -f "${SANDBOX}/reinit.log"
  _run_cmd_harness
  assert_success
  [ ! -e "${SANDBOX}/reinit.log" ]
}

# ── Auto-update on start ─────────────────────────────────────────────────────

@test "cmd_harness auto-runs update --auto before wiring when auto_update is on" {
  rm -f "${SANDBOX}/update.log" "${SANDBOX}/start-args.log"
  echo '{"auto_update": true}' > "${SANDBOX}/.devbot.global.jsonc"
  _write_baseline # keep the reinit quiet

  _run_cmd_harness
  assert_success
  run cat "${SANDBOX}/update.log"
  assert_output "update-called --auto"
}

@test "cmd_harness skips auto-update when auto_update is false" {
  rm -f "${SANDBOX}/update.log" "${SANDBOX}/start-args.log"

  _run_cmd_harness
  assert_success
  [ ! -e "${SANDBOX}/update.log" ]
}

@test "a failed auto-update warns and the start still proceeds" {
  rm -f "${SANDBOX}/update.log" "${SANDBOX}/start-args.log"
  echo '{"auto_update": true}' > "${SANDBOX}/.devbot.global.jsonc"
  _write_baseline

  export UPDATE_RC=1
  _run_cmd_harness
  local out="${output}"
  unset UPDATE_RC

  assert_success
  [[ "${out}" == *"auto-update failed"* ]]
  [[ "${out}" == *"up-called"* ]]
}

# ── Session registry: last-exit tears containers down ────────────────────────
# cmd_harness registers a session before up.sh and releases after start.sh
# returns; when it was the last session, the registry runs bin/down.sh.

@test "cmd_harness tears containers down when the session was the last" {
  rm -f "${SANDBOX}/down.log" "${SANDBOX}/start-args.log"
  _run_cmd_harness
  assert_success
  # No live sessions remain → down called on exit.
  [ -f "${SANDBOX}/down.log" ]
  run cat "${SANDBOX}/down.log"
  assert_output "down-called"
}

@test "a failed start tears containers down without claiming the session ended" {
  rm -f "${SANDBOX}/down.log" "${SANDBOX}/start-args.log"
  # up.sh fails (e.g. `docker compose up` returned non-zero).
  cat > "${SANDBOX}/bin/up.sh" <<'EOF'
#!/usr/bin/env bash
echo "ERROR: docker compose up failed" >&2
exit 1
EOF
  chmod +x "${SANDBOX}/bin/up.sh"

  _run_cmd_harness

  assert_failure
  # Cleanup still runs — half-started containers must not linger...
  [ -f "${SANDBOX}/down.log" ]
  # ...but the last-session message must stay quiet: after a failed start it
  # reads as the CAUSE of the failure rather than its consequence.
  refute_output --partial "Last devbot session ended"
  # And the harness is never started.
  [ ! -f "${SANDBOX}/start-args.log" ]
}

@test "cmd_harness leaves containers up when another session is live" {
  rm -f "${SANDBOX}/down.log" "${SANDBOX}/start-args.log"
  # A concurrent live session: hold a flock on a session file for the duration.
  mkdir -p "${SANDBOX}/storage/run/sessions"
  ( exec 215>"${SANDBOX}/storage/run/sessions/session-99999"; flock -x 215; sleep 3 ) &
  local holder=$!
  sleep 0.3

  _run_cmd_harness
  assert_success
  # Another session is still live → no teardown.
  [ ! -f "${SANDBOX}/down.log" ]

  kill "${holder}" 2>/dev/null || true
}

@test "cmd_harness registers before up.sh and removes its session file on exit" {
  rm -f "${SANDBOX}/down.log" "${SANDBOX}/up.log"
  _run_cmd_harness
  assert_success
  # register ran BEFORE up.sh: the session file existed when up.sh executed.
  run cat "${SANDBOX}/up.log"
  assert_output "sessions-at-up=1"
  # And release unlinked this session's own file on exit.
  local remaining
  remaining="$(find "${SANDBOX}/storage/run/sessions" -maxdepth 1 -name 'session-*' 2>/dev/null | wc -l | tr -d ' ')"
  [ "${remaining}" -eq 0 ]
}

# ── Signal handling: Ctrl-C (SIGINT) also releases the session ───────────────
# EXIT traps do NOT fire on SIGINT, so cmd_harness traps INT TERM EXIT. This
# runs cmd_harness as a foreground child (timeout -s INT delivers SIGINT to
# its group, like Ctrl-C) and asserts the last-exit teardown still ran.
# A harness stub that sleeps keeps the session alive until the signal.

@test "SIGINT releases the session and tears containers down" {
  rm -f "${SANDBOX}/down.log" "${SANDBOX}/start-args.log"
  cat > "${SANDBOX}/src/harnesses/opencode/start.sh" <<EOF
#!/usr/bin/env bash
shift || true
printf '%s\n' "start-opencode" "\$@" > "${SANDBOX}/start-args.log"
sleep 30
EOF
  chmod +x "${SANDBOX}/src/harnesses/opencode/start.sh"

  # timeout sends SIGINT to the command's process group after 2s (Ctrl-C-like).
  cd "${PROJECT}"
  DEV_BOT_ROOT="${SANDBOX}" run timeout -s INT 2 bash -c "
    source '${SANDBOX}/bin/devbot'
    cmd_harness
  "
  cd "${PROJECT_ROOT}"
  # timeout reports 124 when it had to signal — that's expected, not a failure.
  # The teardown runs after the signal and can outlast a fixed sleep under
  # parallel suite load, so wait for its marker with a bound instead.
  local i
  for i in $(seq 1 100); do
    if grep -q "down-called" "${SANDBOX}/down.log" 2>/dev/null; then break; fi
    sleep 0.1
  done
  [ -f "${SANDBOX}/down.log" ]
  run cat "${SANDBOX}/down.log"
  assert_output "down-called"
}

# ── Start refusal outside an initialised project ────────────────────────────
# A bare `devbot` in a folder that was never initialised must say so and point
# at `devbot init`; it must not fall through to up.sh and the harness. The one
# exception is herdr taking the terminal (module on AND its binary resolving),
# covered by its own tests below.

@test "cmd_harness refuses to start a folder that was never initialised" {
  local bare
  bare="$(mktemp -d)"

  cd "${bare}"
  DEV_BOT_ROOT="${SANDBOX}" run bash -c "
    source '${SANDBOX}/bin/devbot'
    cmd_harness
  "
  cd "${PROJECT_ROOT}"

  assert_failure
  assert_output --partial "Not a dev-bot project:"
  assert_output --partial "devbot init"
  refute_output --partial "up-called"
  rm -rf "${bare}"
}

# ── The boot installs herdr when the module is enabled and it is missing ─────

@test "cmd_harness installs herdr and hands it the terminal" {
  # The boot runs the module's own installer, and what it lands is what the
  # launcher sees: a binary outside PATH still takes the terminal, because the
  # helper resolves its path.
  cat >"${SANDBOX}/src/tools/herdr/install.sh" <<INSTALL
#!/usr/bin/env bash
cat > "${HERDR_INSTALL_DIR}/herdr" <<'SH'
#!/usr/bin/env bash
printf 'herdr-ran\n' > "\$(dirname "\$0")/../herdr.log"
SH
chmod +x "${HERDR_INSTALL_DIR}/herdr"
exit 0
INSTALL
  rm -f "${SANDBOX}/herdr.log" "${SANDBOX}/start-args.log"

  _run_cmd_harness

  assert_success
  run cat "${SANDBOX}/herdr.log"
  assert_output "herdr-ran"
  # herdr owns the panes: the harness start belongs to it.
  [ ! -f "${SANDBOX}/start-args.log" ]
}

# ── herdr boot owns no project ──────────────────────────────────────────────
# herdr restores its own workspace and each pane starts the harness in its own
# project, so the boot that hands over to herdr owns none — and it must leave
# the folder it was started from untouched.

@test "cmd_harness hands an uninitialised folder to herdr" {
  local stub="${SANDBOX}/stub-herdr"
  printf '#!/usr/bin/env bash\nprintf "herdr-ran\\n" > "%s/herdr.log"\n' "${SANDBOX}" >"${stub}"
  chmod +x "${stub}"
  export HERDR_BIN_PATH="${stub}"
  local bare
  bare="$(mktemp -d)"
  rm -f "${SANDBOX}/herdr.log" "${SANDBOX}/start-args.log" \
    "${SANDBOX}/up.log" "${SANDBOX}/reinit.log"

  cd "${bare}"
  DEV_BOT_ROOT="${SANDBOX}" run bash -c "
    source '${SANDBOX}/bin/devbot'
    cmd_harness
  "
  cd "${PROJECT_ROOT}"

  assert_success
  run cat "${SANDBOX}/herdr.log"
  assert_output "herdr-ran"
  # The stack still comes up: herdr's panes reach their projects' services.
  run cat "${SANDBOX}/up.log"
  assert_output "sessions-at-up=1"
  # herdr owns the panes — and nothing here may touch this folder: the wiring
  # reinit would scaffold it, and its baseline is missing by construction.
  [ ! -f "${SANDBOX}/start-args.log" ]
  [ ! -f "${SANDBOX}/reinit.log" ]
  [ -z "$(ls -A "${bare}")" ]
  rm -rf "${bare}"
}
