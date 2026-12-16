#!/usr/bin/env bats
# =============================================================================
# src/harnesses/claudecode/tests/dynamic_mcp_tests.bats
# Tests for claudecode/init.sh's dynamic MCP wiring (_wire_mcp).
#
# Mirrors the opencode dynamic-MCP tests: a module init emits
# .claude/<name>.mcp.json for init-time values and _wire_mcp merges it into
# .mcp.json. A disabled module's init does not run, so a leftover manifest is
# stale and must not be wired.
#
# Runs the REAL init.sh against a sandbox project dir.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "${TEST_DIR}/../../../.." && pwd)"
  INIT_SCRIPT="${PROJECT_ROOT}/src/harnesses/claudecode/init.sh"

  SANDBOX_DIR="$(mktemp -d)"

  command -v python3 &>/dev/null || skip "python3 not installed"
  command -v jq &>/dev/null || skip "jq not installed"
  command -v bash &>/dev/null || skip "bash not installed"
}

teardown() {
  rm -rf "${SANDBOX_DIR}" 2>/dev/null || true
}

# _write_project_config <jetbrains-bool>: claudecode must be the selected
# harness for its init to wire anything, and the project config overrides the
# global one.
_write_project_config() {
  cat > "${SANDBOX_DIR}/.devbot.project.jsonc" <<JSONC_EOF
{
  "harness": "claudecode",
  "modules": {
    "jetbrains": $1
  }
}
JSONC_EOF
}

# _put_manifest: the runtime manifest a jetbrains init would have emitted.
_put_manifest() {
  mkdir -p "${SANDBOX_DIR}/.claude"
  cat > "${SANDBOX_DIR}/.claude/jetbrains.mcp.json" <<'JSON_EOF'
{"mcpServers": {"jetbrains": {"type": "http", "url": "http://127.0.0.1:64442/stream", "enabled": true}}}
JSON_EOF
}

# _put_dynamic_manifests: the runtime manifests jetbrains and datasources emit.
# Both carry `enabled` — on the claudecode side that key is dev-bot's
# wire/don't-wire gate, not a Claude Code field.
_put_dynamic_manifests() {
  mkdir -p "${SANDBOX_DIR}/.claude"
  cat > "${SANDBOX_DIR}/.claude/jetbrains.mcp.json" <<'JSON_EOF'
{"mcpServers": {"jetbrains": {"type": "http", "url": "http://127.0.0.1:64442/stream", "enabled": true}}}
JSON_EOF
  cat > "${SANDBOX_DIR}/.claude/datasources-mariadb-dev.mcp.json" <<'JSON_EOF'
{"mcpServers": {"ds-mariadb-dev": {"type": "http", "url": "http://127.0.0.1:18510/mcp/mariadb-dev", "enabled": true}}}
JSON_EOF
}

# _assert_mcp <present|absent>
_assert_mcp() {
  run python3 -c "
import sys
sys.path.insert(0, '${PROJECT_ROOT}/src/_shared')
from read_jsonc import load_jsonc
servers = load_jsonc('${SANDBOX_DIR}/.mcp.json').get('mcpServers', {})
present = 'jetbrains' in servers
assert present == (('$1' == 'present')), (present, servers)
print('DYN-CC-MCP:OK')
"
  assert_success
  grep -qF 'DYN-CC-MCP:OK' <<< "$output" || fail "jetbrains wiring state wrong (expected $1)"
}

@test "dynamic MCP: a disabled module's manifest is not wired" {
  _write_project_config false
  _put_manifest

  run bash "${INIT_SCRIPT}" "${SANDBOX_DIR}"
  assert_success

  _assert_mcp absent
}

@test "dynamic MCP: an enabled module's manifest is wired" {
  _write_project_config true
  _put_manifest

  run bash "${INIT_SCRIPT}" "${SANDBOX_DIR}"
  assert_success

  _assert_mcp present
}

@test "canonical enabled:false servers are not wired on claudecode" {
  # .mcp.json has no per-server on/off (an `enabled` key in it is ignored
  # upstream), so claudecode omits a disabled server entirely rather than
  # wiring it enabled — the same end state opencode reaches by registering it
  # but never starting it (audit-76: a wired-enabled signoz failed to connect).
  _write_project_config true

  run bash "${INIT_SCRIPT}" "${SANDBOX_DIR}"
  assert_success

  run python3 -c "
import json
servers = json.load(open('${SANDBOX_DIR}/.mcp.json'))['mcpServers']
for name in ('atlassian', 'chrome-devtools', 'notion', 'playwright', 'signoz'):
    assert name not in servers, (name, sorted(servers))
print('CC-DISABLED-OMITTED:OK')
"
  assert_success
  grep -qF 'CC-DISABLED-OMITTED:OK' <<< "$output" || fail "a disabled server leaked into .mcp.json"
}

@test "canonical enabled:false + enabled_when_untoggled is wired on claudecode" {
  # A server that ships off on opencode can ask for Claude Code's always-on
  # wiring, since this client has no per-server switch to toggle.
  cat > "${SANDBOX_DIR}/.devbot.project.jsonc" <<'JSONC_EOF'
{ "harness": "claudecode", "modules": { "sonarqube": true } }
JSONC_EOF

  run bash "${INIT_SCRIPT}" "${SANDBOX_DIR}"
  assert_success

  run python3 -c "
import json
servers = json.load(open('${SANDBOX_DIR}/.mcp.json'))['mcpServers']
entry = servers.get('sonarqube')
assert entry is not None, sorted(servers)
assert 'enabled' not in entry, entry
print('CC-UNTOGGLED-WIRED:OK')
"
  assert_success
  grep -qF 'CC-UNTOGGLED-WIRED:OK' <<< "$output" || fail "enabled_when_untoggled server not wired on claudecode"
}

@test "dynamic MCP: the enabled gate is not written into .mcp.json" {
  # `enabled` is dev-bot's wire/don't-wire gate on a dynamic manifest, not a
  # Claude Code field. Carrying it into .mcp.json would claim a state the client
  # ignores — and an unrecognized key in a strictly validated .mcp.json risks
  # the whole file.
  #
  # The harness and both dynamic owners are named explicitly so the test cannot
  # inherit a developer config that selects another harness or disables them.
  printf '{\n  "harness": "claudecode", "modules": { "jetbrains": true, "datasources": true }\n}\n' \
    > "${SANDBOX_DIR}/.devbot.project.jsonc"
  _put_dynamic_manifests

  run bash "${INIT_SCRIPT}" "${SANDBOX_DIR}"
  assert_success

  run python3 -c "
import json
servers = json.load(open('${SANDBOX_DIR}/.mcp.json'))['mcpServers']
for name in ('jetbrains', 'ds-mariadb-dev'):
    entry = servers.get(name)
    assert entry is not None, (name, sorted(servers))
    assert 'enabled' not in entry, (name, entry)
print('CC-DYN-GATE-DROPPED:OK')
"
  assert_success
  grep -qF 'CC-DYN-GATE-DROPPED:OK' <<< "$output" || fail ".mcp.json carries the dev-bot enabled gate"
}

@test "the websearch module is still wired where the harness has no built-in search" {
  # opencode-v2 excludes this module because it ships an equivalent tool.
  # Claudecode has no such tool, so the module must keep working here — a future
  # harness must not inherit the exclusion by accident.
  _write_project_config true

  run bash "${INIT_SCRIPT}" "${SANDBOX_DIR}"
  assert_success

  run python3 - "${SANDBOX_DIR}/.mcp.json" <<'PY'
import json, sys

servers = json.load(open(sys.argv[1]))["mcpServers"]
assert "websearch" in servers, sorted(servers)
assert servers["websearch"]["url"].startswith("https://mcp.exa.ai/"), servers["websearch"]
print("WS-WIRED:OK")
PY
  assert_success
  assert_output --partial "WS-WIRED:OK"
}

# ── the install root is established, not inherited ───────────────────────────
# init.sh sources _shared through $DEV_BOT_ROOT; reading it before defaulting
# meant only a shell that happens to export it survived `set -u`.

@test "init runs without DEV_BOT_ROOT in the environment" {
  _write_project_config true

  run env -u DEV_BOT_ROOT bash "${INIT_SCRIPT}" "${SANDBOX_DIR}"
  assert_success
  [ -f "${SANDBOX_DIR}/.mcp.json" ]
}
