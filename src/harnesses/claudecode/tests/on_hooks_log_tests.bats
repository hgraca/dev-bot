#!/usr/bin/env bats
# =============================================================================
# src/harnesses/claudecode/tests/on_hooks_log_tests.bats
# Functional tests for on-hooks.py honoring each hook manifest's "log" field.
#
# Guards audit-31 §5: the startup/stop/post-bash phases called quiet()
# unconditionally, discarding a hook's output even when the manifest declared
# a "log" path. Only the post-file phase (run_file_edits) branched on "log".
# A developer troubleshooting "does the session-start prune actually run?" by
# grepping memory-index.log saw nothing and wrongly concluded it didn't — the
# self-heal worked, but its evidence trail was broken. All phases must route
# output to the declared log file (mirroring run_file_edits), falling back to
# quiet() only when no log path is declared.
#
# Sandbox pattern (mirrors on_hooks_pre_tool_tests.bats): on-hooks.py computes
# DEV_BOT_ROOT from its own file location (4 levels up from hooks/), so the
# real script is copied into the sandbox at the same relative depth and reads
# manifests from the sandbox's src/agentic tree.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "${TEST_DIR}/../../../.." && pwd)"

  SANDBOX_DIR="$(mktemp -d)"

  # The worktree resolver prefers CLAUDE_PROJECT_DIR (audit-80 FAIL-1). A
  # claudecode session exports it, so unset it to keep these tests pinned to
  # the payload cwd unless a test sets it explicitly.
  unset CLAUDE_PROJECT_DIR

  command -v python3 &>/dev/null || skip "python3 not installed"
}

teardown() {
  rm -rf "${SANDBOX_DIR}" 2>/dev/null || true
}

# _setup_sandbox: copy on-hooks.py to the sandbox at a depth that makes its
# DEV_BOT_ROOT resolve to the sandbox, then create a fake logging module whose
# script echoes a marker.
_setup_sandbox() {
  mkdir -p "${SANDBOX_DIR}/src/harnesses/claudecode/hooks"
  cp "${PROJECT_ROOT}/src/harnesses/claudecode/hooks/on-hooks.py" \
    "${SANDBOX_DIR}/src/harnesses/claudecode/hooks/on-hooks.py"

  mkdir -p "${SANDBOX_DIR}/src/agentic/fakelog"
  printf '%s\n' '#!/usr/bin/env bash' 'echo "log-marker-ran"' \
    > "${SANDBOX_DIR}/src/agentic/fakelog/log.sh"
  chmod +x "${SANDBOX_DIR}/src/agentic/fakelog/log.sh"
}

# _write_manifest <event> <log-or-empty>: write a single-hook manifest for the
# given event, with a "log" field only when the second arg is non-empty.
_write_manifest() {
  local event="$1"
  local log_field="$2"

  local log_json=""
  if [[ -n "${log_field}" ]]; then
    log_json=", \"log\": \"${log_field}\""
  fi

  cat > "${SANDBOX_DIR}/src/agentic/fakelog/hooks.json" <<JSON
{
  "hooks": [
    {
      "id": "fakelog",
      "event": "${event}",
      "run": ["bash", "{module}/log.sh"]${log_json}
    }
  ]
}
JSON
}

# _run_phase <phase> <stdin-json>: feed a JSON event to on-hooks.py.
_run_phase() {
  local phase="$1"
  local stdin_json="$2"
  printf '%s\n' "${stdin_json}" \
    | python3 "${SANDBOX_DIR}/src/harnesses/claudecode/hooks/on-hooks.py" "${phase}"
}

# ── startup (session.created) ────────────────────────────────────────────────

@test "startup phase honors hook log: output lands in the declared log file" {
  _setup_sandbox
  _write_manifest "session.created" ".agents/logs/fakelog.log"

  run _run_phase startup "{\"cwd\":\"${SANDBOX_DIR}\"}"
  assert_success

  local log="${SANDBOX_DIR}/.agents/logs/fakelog.log"
  assert [ -f "${log}" ]
  run cat "${log}"
  assert_output --partial "fakelog"
  assert_output --partial "log-marker-ran"
}

@test "startup phase without a log field stays quiet (no log file created)" {
  _setup_sandbox
  _write_manifest "session.created" ""

  run _run_phase startup "{\"cwd\":\"${SANDBOX_DIR}\"}"
  assert_success

  refute [ -e "${SANDBOX_DIR}/.agents" ]
}

# ── stop (session.idle) ──────────────────────────────────────────────────────

@test "stop phase honors hook log: output lands in the declared log file" {
  _setup_sandbox
  _write_manifest "session.idle" ".agents/logs/fakelog.log"

  run _run_phase stop "{\"cwd\":\"${SANDBOX_DIR}\",\"session_id\":\"sess-1\"}"
  assert_success

  local log="${SANDBOX_DIR}/.agents/logs/fakelog.log"
  assert [ -f "${log}" ]
  run cat "${log}"
  assert_output --partial "fakelog"
  assert_output --partial "log-marker-ran"
}

# _write_forward_manifest <event> [log]: a hook whose stdout is the host's answer.
_write_forward_manifest() {
  local event="$1"
  local log_field="${2:-}"
  local log_json=""
  [[ -n "${log_field}" ]] && log_json=", \"log\": \"${log_field}\""
  cat >"${SANDBOX_DIR}/src/agentic/fakelog/hooks.json" <<JSON
{
  "hooks": [
    {
      "id": "fakelog",
      "event": "${event}",
      "run": ["bash", "{module}/log.sh"],
      "forward": true${log_json}
    }
  ]
}
JSON
}

@test "stop phase forwards a hook's stdout to the host when the manifest asks" {
  # A Stop decision is the hook's stdout: swallowed into a log or DEVNULL it
  # never reaches Claude Code, and the rule it carries never fires.
  _setup_sandbox
  _write_forward_manifest "session.idle"

  run _run_phase stop "{\"cwd\":\"${SANDBOX_DIR}\",\"session_id\":\"sess-1\"}"
  assert_success
  assert_output --partial "log-marker-ran"
}

@test "a forwarded hook still logs when it declares a log" {
  _setup_sandbox
  _write_forward_manifest "session.idle" ".agents/logs/fakelog.log"

  run _run_phase stop "{\"cwd\":\"${SANDBOX_DIR}\",\"session_id\":\"sess-1\"}"
  assert_success
  assert_output --partial "log-marker-ran"

  run cat "${SANDBOX_DIR}/.agents/logs/fakelog.log"
  assert_output --partial "log-marker-ran"
}

@test "stop phase still swallows stdout without the forward flag" {
  _setup_sandbox
  _write_manifest "session.idle" ""

  run _run_phase stop "{\"cwd\":\"${SANDBOX_DIR}\",\"session_id\":\"sess-1\"}"
  assert_success
  refute_output --partial "log-marker-ran"
}

# ── post-bash (command.after) ────────────────────────────────────────────────

@test "post-bash phase honors hook log: output lands in the declared log file" {
  _setup_sandbox
  _write_manifest "command.after" ".agents/logs/fakelog.log"

  run _run_phase post-bash \
    "{\"cwd\":\"${SANDBOX_DIR}\",\"tool_input\":{\"command\":\"git commit -m x\"},\"tool_output\":{\"exit_code\":0}}"
  assert_success

  local log="${SANDBOX_DIR}/.agents/logs/fakelog.log"
  assert [ -f "${log}" ]
  run cat "${log}"
  assert_output --partial "fakelog"
  assert_output --partial "log-marker-ran"
}

@test "post-bash phase skips failed commands (exit_code non-zero) and writes no log" {
  _setup_sandbox
  _write_manifest "command.after" ".agents/logs/fakelog.log"

  run _run_phase post-bash \
    "{\"cwd\":\"${SANDBOX_DIR}\",\"tool_input\":{\"command\":\"false\"},\"tool_output\":{\"exit_code\":1}}"
  assert_success

  refute [ -e "${SANDBOX_DIR}/.agents" ]
}


# ── audit-55 FAIL: a hook with a declared log must ALWAYS create the log ─────
# Formatters print nothing on success (stderr only on failure), so the old
# stdout-only gate left format-*.log never created and failures invisible.

_setup_sandbox_extra_scripts() {
  _setup_sandbox
  printf '%s\n' '#!/usr/bin/env bash' 'exit 0' \
    > "${SANDBOX_DIR}/src/agentic/fakelog/silent.sh"
  printf '%s\n' '#!/usr/bin/env bash' 'echo "boom on stderr" >&2' 'exit 1' \
    > "${SANDBOX_DIR}/src/agentic/fakelog/fail.sh"
  chmod +x "${SANDBOX_DIR}/src/agentic/fakelog/silent.sh" \
    "${SANDBOX_DIR}/src/agentic/fakelog/fail.sh"
}

_write_manifest_run() {
  local event="$1"
  local log_field="$2"
  local script="$3"
  local log_json=""
  if [[ -n "${log_field}" ]]; then
    log_json=", \"log\": \"${log_field}\""
  fi
  cat > "${SANDBOX_DIR}/src/agentic/fakelog/hooks.json" <<JSON
{
  "hooks": [
    {
      "id": "fakelog",
      "event": "${event}",
      "run": ["bash", "{module}/${script}"]${log_json}
    }
  ]
}
JSON
}

@test "silent hook with a declared log still writes the log (ok marker)" {
  _setup_sandbox_extra_scripts
  _write_manifest_run "session.created" ".agents/logs/fakelog.log" "silent.sh"

  run _run_phase startup "{\"cwd\":\"${SANDBOX_DIR}\"}"
  assert_success

  local log="${SANDBOX_DIR}/.agents/logs/fakelog.log"
  assert [ -f "${log}" ]
  run cat "${log}"
  assert_output --partial "fakelog"
  assert_output --partial "ok (no output)"
}

@test "failing hook logs stderr and exit code" {
  _setup_sandbox_extra_scripts
  _write_manifest_run "session.created" ".agents/logs/fakelog.log" "fail.sh"

  run _run_phase startup "{\"cwd\":\"${SANDBOX_DIR}\"}"
  assert_success

  local log="${SANDBOX_DIR}/.agents/logs/fakelog.log"
  assert [ -f "${log}" ]
  run cat "${log}"
  assert_output --partial "boom on stderr"
  assert_output --partial "exit=1"
}

# ── audit-80 FAIL-1: the worktree is the project root, not the live shell cwd ─
# Claude Code's payload `cwd` is the session's current directory, which persists
# across Bash calls. Keying the worktree on it wrote hook logs into a stray
# nested .agents/ tree once the shell left the project root.

@test "post-file: log follows CLAUDE_PROJECT_DIR, not the drifted shell cwd" {
  _setup_sandbox
  _write_manifest "file.edited" ".agents/logs/fakelog.log"
  mkdir -p "${SANDBOX_DIR}/sub/dir"
  : > "${SANDBOX_DIR}/sub/dir/probe.md"

  export CLAUDE_PROJECT_DIR="${SANDBOX_DIR}"
  run _run_phase post-file \
    "{\"cwd\":\"${SANDBOX_DIR}/sub/dir\",\"tool_input\":{\"file_path\":\"${SANDBOX_DIR}/sub/dir/probe.md\"}}"
  assert_success

  assert [ -f "${SANDBOX_DIR}/.agents/logs/fakelog.log" ]
  refute [ -e "${SANDBOX_DIR}/sub/dir/.agents/logs/fakelog.log" ]
}

@test "post-file: falls back to the git toplevel when CLAUDE_PROJECT_DIR is unset" {
  _setup_sandbox
  _write_manifest "file.edited" ".agents/logs/fakelog.log"
  git -C "${SANDBOX_DIR}" init -q
  mkdir -p "${SANDBOX_DIR}/sub/dir"
  : > "${SANDBOX_DIR}/sub/dir/probe.md"

  run _run_phase post-file \
    "{\"cwd\":\"${SANDBOX_DIR}/sub/dir\",\"tool_input\":{\"file_path\":\"${SANDBOX_DIR}/sub/dir/probe.md\"}}"
  assert_success

  assert [ -f "${SANDBOX_DIR}/.agents/logs/fakelog.log" ]
  refute [ -e "${SANDBOX_DIR}/sub/dir/.agents/logs/fakelog.log" ]
}

# ── audit-80 N2: the header is written BEFORE the hook runs ───────────────────
# A hook that backgrounds the real work (memory reindex) wrote its output to the
# declared log before run_and_log appended the header, so the header appeared
# below the job's lines.

@test "hook-log header precedes output the hook itself writes (background job)" {
  _setup_sandbox
  printf '%s\n' '#!/usr/bin/env bash' 'mkdir -p .agents/logs' \
    'echo "background-line" >> .agents/logs/fakelog.log' \
    > "${SANDBOX_DIR}/src/agentic/fakelog/bg.sh"
  chmod +x "${SANDBOX_DIR}/src/agentic/fakelog/bg.sh"
  _write_manifest_run "session.created" ".agents/logs/fakelog.log" "bg.sh"

  run _run_phase startup "{\"cwd\":\"${SANDBOX_DIR}\"}"
  assert_success

  local log="${SANDBOX_DIR}/.agents/logs/fakelog.log"
  local header_line bg_line
  header_line="$(grep -n 'fakelog' "${log}" | head -1 | cut -d: -f1)"
  bg_line="$(grep -n 'background-line' "${log}" | head -1 | cut -d: -f1)"
  [ -n "${header_line}" ] && [ -n "${bg_line}" ] \
    || fail "expected both the hook header and the background line in ${log}"
  [ "${header_line}" -lt "${bg_line}" ] \
    || fail "header (line ${header_line}) must precede background output (line ${bg_line})"
}

@test "stop phase hands the transcript path to the hook" {
  # A Stop hook that reports on the finished turn cannot read it otherwise.
  _setup_sandbox
  printf '%s\n' '#!/usr/bin/env bash' 'printf "%s\n" "$*"' \
    >"${SANDBOX_DIR}/src/agentic/fakelog/log.sh"
  cat >"${SANDBOX_DIR}/src/agentic/fakelog/hooks.json" <<'JSON'
{
  "hooks": [
    {
      "id": "fakelog",
      "event": "session.idle",
      "run": ["bash", "{module}/log.sh", "--transcript", "{transcript}"],
      "log": ".agents/logs/fakelog.log"
    }
  ]
}
JSON

  run _run_phase stop "{\"cwd\":\"${SANDBOX_DIR}\",\"session_id\":\"s1\",\"transcript_path\":\"/tmp/t.jsonl\"}"
  assert_success

  run cat "${SANDBOX_DIR}/.agents/logs/fakelog.log"
  assert_output --partial "--transcript /tmp/t.jsonl"
}

@test "a module disabled in the project config runs no hooks" {
  _setup_sandbox
  # The disabled-module resolver reads JSONC through the shared helper, which
  # the sandbox must carry at the same relative depth as a real install.
  mkdir -p "${SANDBOX_DIR}/src/_shared"
  cp "${PROJECT_ROOT}/src/_shared/read_jsonc.py" "${SANDBOX_DIR}/src/_shared/read_jsonc.py"
  printf '{ "modules": { "fakelog": false } }\n' >"${SANDBOX_DIR}/.devbot.project.jsonc"
  _write_manifest "session.created" ".agents/logs/fakelog.log"

  run _run_phase startup "{\"cwd\":\"${SANDBOX_DIR}\"}"
  assert_success

  refute [ -e "${SANDBOX_DIR}/.agents/logs/fakelog.log" ]
}
