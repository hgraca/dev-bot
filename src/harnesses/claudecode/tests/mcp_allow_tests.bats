#!/usr/bin/env bats
# =============================================================================
# src/harnesses/claudecode/tests/mcp_allow_tests.bats
# _grant_mcp_tools — the permission rules for servers this run registered.
#
# An unattended session cannot answer Claude Code's per-MCP-tool approval prompt,
# so a server dev-bot wired would be unusable headlessly (the audit's websearch
# probe was refused for exactly that). The grant must track what dev-bot wired:
# enabling a module adds its rule, disabling it retires it, and a project's own
# rules are never touched.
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
  # caller's cwd, so setting them before would be overwritten.
  source "${SANDBOX_DIR}/init.sh"
  PROJECT_DIR="${SANDBOX_DIR}"
  CLAUDE_DIR="${SANDBOX_DIR}/.claude"
  DEV_BOT_ROOT="${PROJECT_ROOT}"
  printf '{ "harness": "claudecode" }\n' >"${PROJECT_DIR}/.devbot.project.jsonc"
}

_allow() {
  python3 -c "import json;print('\n'.join(json.load(open('${CLAUDE_DIR}/settings.local.json'))['permissions']['allow']))"
}

@test "one wildcard rule per registered server" {
  _sandbox
  cat >"${MCP_CONFIG}" <<'EOF'
{ "mcpServers": { "websearch": {}, "devbot-tools": {}, "my.server": {} } }
EOF
  run _grant_mcp_tools "${MCP_CONFIG}"
  assert_success

  run _allow
  assert_line "mcp__websearch__*"
  assert_line "mcp__devbot-tools__*"
  # Every character outside [A-Za-z0-9_-] becomes `_` (the host reads tool names
  # that way).
  assert_line "mcp__my_server__*"
  refute_output --partial "mcp__*"
}

@test "a project's own rules survive, and a rule dev-bot wrote is retired when its server goes" {
  _sandbox
  printf '{ "mcpServers": { "websearch": {}, "context7": {} } }\n' >"${MCP_CONFIG}"
  printf '{\n  "permissions": { "allow": ["Bash(git status)"] }\n}\n' >"${CLAUDE_DIR}/settings.local.json"
  _grant_mcp_tools "${MCP_CONFIG}"
  run _allow
  assert_line "mcp__websearch__*"
  assert_line "mcp__context7__*"
  assert_line "Bash(git status)"

  # The module that provided context7 is disabled: it is no longer registered.
  printf '{ "mcpServers": { "websearch": {} } }\n' >"${MCP_CONFIG}"
  run _grant_mcp_tools "${MCP_CONFIG}"
  assert_success
  run _allow
  assert_line "mcp__websearch__*"
  refute_output --partial "mcp__context7__*"
  # The project's own rule was never ours to remove.
  assert_line "Bash(git status)"
}

@test "claude_mcp_allow=false writes nothing and retires what dev-bot wrote" {
  _sandbox
  printf '{ "mcpServers": { "websearch": {} } }\n' >"${MCP_CONFIG}"
  _grant_mcp_tools "${MCP_CONFIG}"
  run _allow
  assert_line "mcp__websearch__*"

  printf '{ "harness": "claudecode", "claude_mcp_allow": false }\n' >"${PROJECT_DIR}/.devbot.project.jsonc"
  run _grant_mcp_tools "${MCP_CONFIG}"
  assert_success
  assert_output --partial "claude_mcp_allow=false"
  run _allow
  refute_output --partial "mcp__websearch__*"
}

@test "a second run is byte-stable" {
  _sandbox
  printf '{ "mcpServers": { "websearch": {} } }\n' >"${MCP_CONFIG}"
  _grant_mcp_tools "${MCP_CONFIG}"
  local first
  first="$(md5sum "${CLAUDE_DIR}/settings.local.json" | cut -d' ' -f1)"
  run _grant_mcp_tools "${MCP_CONFIG}"
  assert_success
  assert_equal "$(md5sum "${CLAUDE_DIR}/settings.local.json" | cut -d' ' -f1)" "${first}"
}

@test "an unreadable settings file is left alone" {
  _sandbox
  printf '{ "mcpServers": { "websearch": {} } }\n' >"${MCP_CONFIG}"
  printf 'not json at all\n' >"${CLAUDE_DIR}/settings.local.json"
  run _grant_mcp_tools "${MCP_CONFIG}"
  assert_success
  run cat "${CLAUDE_DIR}/settings.local.json"
  assert_output "not json at all"
}
