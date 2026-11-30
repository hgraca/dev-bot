#!/usr/bin/env bats
# =============================================================================
# src/harnesses/claudecode/tests/mcp_allow_tests.bats
# _grant_mcp_tools: the permission rules for servers this run registered.
#
# Claude Code asks for approval per MCP tool until `permissions.allow` covers
# it, and an unattended session cannot answer — the audit's websearch probe was
# refused for exactly this (audit-01 NOTE 3). The rule shape is the host's: the
# wildcard is legal only after a literal `mcp__<server>__` prefix, so a bare
# `mcp__<server>` is an allow rule that matches nothing.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")" && pwd)"
  PROJECT_ROOT="$(cd "${TEST_DIR}/../../../.." && pwd)"

  SANDBOX_DIR="$(mktemp -d)"
  command -v python3 &>/dev/null || skip "python3 not installed"
}

teardown() {
  rm -rf "${SANDBOX_DIR}" 2>/dev/null || true
}

# _sandbox: init.sh without its main body, plus the stubs it sources — the
# pattern init_tests.bats uses, so only the function under test runs.
_sandbox() {
  sed '/^# ── main/,$d' "${PROJECT_ROOT}/src/harnesses/claudecode/init.sh" >"${SANDBOX_DIR}/init.sh"
  cat >"${SANDBOX_DIR}/functions.sh" <<'EOF'
#!/usr/bin/env bash
_info() { echo "INFO: $*"; }
_ok() { echo "OK: $*"; }
_skip() { echo "SKIP: $*"; }
_warn() { echo "WARN: $*"; }
_error() { echo "ERROR: $*" >&2; }
_fatal() { echo "FATAL: $*" >&2; }
_log() { echo "LOG: $*"; }
EOF
  mkdir -p "${SANDBOX_DIR}/src/_shared"
  cp "${SANDBOX_DIR}/functions.sh" "${SANDBOX_DIR}/src/_shared/functions.sh"

  mkdir -p "${SANDBOX_DIR}/.claude"
  printf '{\n  "hooks": {}\n}\n' >"${SANDBOX_DIR}/.claude/settings.local.json"
  MCP_CONFIG="${SANDBOX_DIR}/.mcp.json"

  # Source FIRST: init.sh assigns PROJECT_DIR/CLAUDE_DIR at load time from the
  # caller's cwd, so setting them before would be overwritten and the test would
  # write into the checkout.
  source "${SANDBOX_DIR}/init.sh"
  PROJECT_DIR="${SANDBOX_DIR}"
  CLAUDE_DIR="${SANDBOX_DIR}/.claude"
}

_allow() {
  python3 -c "import json;print('\n'.join(json.load(open('${CLAUDE_DIR}/settings.local.json'))['permissions']['allow']))"
}

@test "one wildcard rule per registered server, scoped to that server" {
  _sandbox
  cat >"${MCP_CONFIG}" <<'EOF'
{ "mcpServers": { "websearch": {}, "devbot-tools": {}, "my.server": {}, "a:b": {} } }
EOF
  run _grant_mcp_tools "${MCP_CONFIG}"
  assert_success

  run _allow
  assert_line "mcp__websearch__*"
  assert_line "mcp__devbot-tools__*"
  # Every character outside [A-Za-z0-9_-] becomes `_` (the host reads tool
  # names that way), not only a `.`.
  assert_line "mcp__my_server__*"
  assert_line "mcp__a_b__*"
  refute_output --partial "mcp__*"
}

@test "a server this run did not register is not granted" {
  _sandbox
  printf '{ "mcpServers": { "websearch": {} } }\n' >"${MCP_CONFIG}"
  # A server the project configured itself, in a previous run.
  printf '{\n  "permissions": { "allow": ["mcp__github__*", "Bash(git status)"] }\n}\n' >"${CLAUDE_DIR}/settings.local.json"

  run _grant_mcp_tools "${MCP_CONFIG}"
  assert_success

  run _allow
  assert_line "mcp__websearch__*"
  # The project's own rules survive untouched.
  assert_line "mcp__github__*"
  assert_line "Bash(git status)"
}

@test "a second run adds nothing" {
  _sandbox
  printf '{ "mcpServers": { "websearch": {} } }\n' >"${MCP_CONFIG}"
  _grant_mcp_tools "${MCP_CONFIG}"
  local first
  first="$(md5sum "${CLAUDE_DIR}/settings.local.json" | cut -d' ' -f1)"

  run _grant_mcp_tools "${MCP_CONFIG}"
  assert_success
  assert_equal "$(md5sum "${CLAUDE_DIR}/settings.local.json" | cut -d' ' -f1)" "${first}"
}

@test "an unreadable settings file is left alone, not overwritten" {
  _sandbox
  printf '{ "mcpServers": { "websearch": {} } }\n' >"${MCP_CONFIG}"
  printf 'not json at all\n' >"${CLAUDE_DIR}/settings.local.json"

  run _grant_mcp_tools "${MCP_CONFIG}"
  assert_success
  run cat "${CLAUDE_DIR}/settings.local.json"
  assert_output "not json at all"
}
