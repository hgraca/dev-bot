#!/usr/bin/env bats
# =============================================================================
# src/agentic/amplitude/tests/amplitude_tests.bats
# Tests for the amplitude module.
#
# The module is a declaration + per-project init: `amplitude.host` (project over
# global) selects the data-residency region and init.sh emits one harness-native
# dynamic manifest for a server named `amplitude-<region>`. The region is part of
# the server name because opencode stores MCP authentication per server name: one
# `amplitude` key would make an EU and a US project share a credential.
#
# The server ships disabled — opencode keeps it wired-but-not-started so it is
# connected from the harness; claudecode omits a disabled server from .mcp.json.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "${TEST_DIR}/.." && pwd)"
  INIT="${MODULE_DIR}/init.sh"

  command -v jq &>/dev/null || skip "jq not installed"

  TMP="$(mktemp -d)"
  export DEV_BOT_ROOT="${TMP}/devbot"
  mkdir -p "${DEV_BOT_ROOT}"
  PROJECT="${TMP}/project"
  mkdir -p "${PROJECT}"
  : >"${DEV_BOT_ROOT}/.devbot.global.jsonc"
}

teardown() {
  rm -rf "${TMP}"
}

set_global() { printf '%s\n' "$1" >"${DEV_BOT_ROOT}/.devbot.global.jsonc"; }
set_project() { printf '%s\n' "$1" >"${PROJECT}/.devbot.project.jsonc"; }

# Print one manifest entry as sorted JSON, so a test can assert it exactly.
entry() {
  python3 -c '
import json, sys
data = json.load(open(sys.argv[1]))
print(json.dumps(data[sys.argv[2]], sort_keys=True))
' "$1" "$2"
}

EU_URL="https://mcp.eu.amplitude.com/mcp"
US_URL="https://mcp.amplitude.com/mcp"

# ── emission ─────────────────────────────────────────────────────────────────

@test "registers the EU server disabled when no host is configured" {
  # EU is the module's default: an unset host must not leave the project without
  # a server, and must not fall through to the US one.
  run bash "${INIT}" "${PROJECT}"
  assert_success

  [ -f "${PROJECT}/.opencode/amplitude-eu.mcp.json" ]
  run entry "${PROJECT}/.opencode/amplitude-eu.mcp.json" "amplitude-eu"
  assert_output "{\"enabled\": false, \"type\": \"remote\", \"url\": \"${EU_URL}\"}"
}

@test "maps amplitude.host to the region's host" {
  set_global '{"amplitude": {"host": "us"}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  run entry "${PROJECT}/.opencode/amplitude-us.mcp.json" "amplitude-us"
  assert_output "{\"enabled\": false, \"type\": \"remote\", \"url\": \"${US_URL}\"}"
}

@test "an explicit eu host matches the unset default" {
  set_global '{"amplitude": {"host": "eu"}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  run entry "${PROJECT}/.opencode/amplitude-eu.mcp.json" "amplitude-eu"
  assert_output "{\"enabled\": false, \"type\": \"remote\", \"url\": \"${EU_URL}\"}"
}

@test "each region gets its own server key, so the credentials cannot collide" {
  # opencode keys MCP auth by server name: one shared `amplitude` key would let a
  # US project overwrite an EU project's token (or leave one unauthorised).
  set_global '{"amplitude": {"host": "eu"}}'
  run bash "${INIT}" "${PROJECT}"
  assert_success
  local eu_key
  eu_key="$(python3 -c 'import json,sys; print(sorted(json.load(open(sys.argv[1]))))' "${PROJECT}/.opencode/amplitude-eu.mcp.json")"

  set_global '{"amplitude": {"host": "us"}}'
  run bash "${INIT}" "${PROJECT}"
  assert_success
  local us_key
  us_key="$(python3 -c 'import json,sys; print(sorted(json.load(open(sys.argv[1]))))' "${PROJECT}/.opencode/amplitude-us.mcp.json")"

  [ "${eu_key}" != "${us_key}" ]
  assert_equal "${eu_key}" "['amplitude-eu']"
  assert_equal "${us_key}" "['amplitude-us']"
  # Switching region retires the previous region's server.
  [ ! -f "${PROJECT}/.opencode/amplitude-eu.mcp.json" ]
}

@test "the canonical manifest needs no command, env or oauth key" {
  # It is a hosted server reached over HTTP with OAuth: no local process to
  # start and no credential to carry, so oauth stays auto-detected.
  set_global '{"amplitude": {"host": "eu"}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  run python3 -c '
import json, sys
m = json.load(open(sys.argv[1]))["mcp"]["amplitude-eu"]
assert m["type"] == "http", m
assert "command" not in m, m
assert "env" not in m, m
assert "oauth" not in m, m
print("SHAPE:OK")
' "${PROJECT}/.agents/mcp-runtime/amplitude-eu.json"
  assert_success
  assert_output --partial "SHAPE:OK"
}

@test "the claudecode manifest omits a server the config disables" {
  set_global '{"amplitude": {"host": "eu"}}'
  set_project '{"harness": "claudecode"}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  [ ! -e "${PROJECT}/.claude/amplitude-eu.mcp.json" ]
}

@test "amplitude.enabled true wires the claudecode server" {
  # `enabled` is dev-bot's wire/don't-wire gate, not a Claude Code field, so an
  # enabled server is wired without carrying a key the client would reject.
  set_global '{"amplitude": {"host": "eu", "enabled": true}}'
  set_project '{"harness": "claudecode"}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  run python3 -c '
import json, sys
data = json.load(open(sys.argv[1]))["mcpServers"]["amplitude-eu"]
print(sorted(data), data["type"], data["url"])
' "${PROJECT}/.claude/amplitude-eu.mcp.json"
  assert_output "['type', 'url'] http ${EU_URL}"
}

@test "amplitude.enabled true registers the opencode server enabled" {
  set_global '{"amplitude": {"host": "us", "enabled": true}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  run entry "${PROJECT}/.opencode/amplitude-us.mcp.json" "amplitude-us"
  assert_output "{\"enabled\": true, \"type\": \"remote\", \"url\": \"${US_URL}\"}"
}

# ── precedence ───────────────────────────────────────────────────────────────

@test "a project host overrides the global one" {
  set_global '{"amplitude": {"host": "eu"}}'
  set_project '{"amplitude": {"host": "us"}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  run entry "${PROJECT}/.opencode/amplitude-us.mcp.json" "amplitude-us"
  assert_output --partial "\"url\": \"${US_URL}\""
}

@test "a project enabled flag overrides the global one" {
  set_global '{"amplitude": {"host": "eu", "enabled": true}}'
  set_project '{"amplitude": {"enabled": false}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  run entry "${PROJECT}/.opencode/amplitude-eu.mcp.json" "amplitude-eu"
  assert_output --partial '"enabled": false'
}

# ── invalid / absent ─────────────────────────────────────────────────────────

@test "rejects an unknown region instead of building a broken URL" {
  # The wrong host does not fail loudly at call time — OAuth fails and the
  # client lists no projects — so init has to catch the typo.
  set_global '{"amplitude": {"host": "apac"}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  [ ! -e "${PROJECT}/.opencode" ]
  assert_output --partial "not a known region"
}

@test "prunes the manifest and registered key when the region becomes invalid" {
  set_global '{"amplitude": {"host": "eu"}}'
  run bash "${INIT}" "${PROJECT}"
  assert_success

  printf '{\n  "mcp": {\n    "amplitude-eu": { "type": "remote", "url": "x" },\n    "other": { "type": "remote", "url": "y" }\n  }\n}\n' \
    >"${PROJECT}/opencode.jsonc"

  set_global '{"amplitude": {"host": "apac"}}'
  run bash "${INIT}" "${PROJECT}"
  assert_success

  [ ! -f "${PROJECT}/.opencode/amplitude-eu.mcp.json" ]
  [ ! -f "${PROJECT}/.claude/amplitude-eu.mcp.json" ]
  run python3 -c '
import json, sys
print(sorted(json.load(open(sys.argv[1]))["mcp"]))
' "${PROJECT}/opencode.jsonc"
  assert_output "['other']"
}

@test "does nothing when the module is disabled for the project" {
  set_global '{"modules": {"amplitude": false}, "amplitude": {"host": "eu"}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  [ ! -e "${PROJECT}/.opencode" ]
  [ ! -e "${PROJECT}/.claude" ]
}

@test "prunes the manifest and registered key when the module is disabled" {
  # A fresh project proves nothing: the branch could be missing its retire call
  # and still write nothing. The documented promise is that disabling prunes
  # what a previous run wrote, so this test starts from a registered server.
  set_global '{"amplitude": {"host": "eu"}, "modules": {"amplitude": true}}'
  run bash "${INIT}" "${PROJECT}"
  assert_success
  [ -f "${PROJECT}/.opencode/amplitude-eu.mcp.json" ]

  printf '{\n  "mcp": {\n    "amplitude-eu": { "type": "remote", "url": "x" },\n    "other": { "type": "remote", "url": "y" }\n  }\n}\n' \
    >"${PROJECT}/opencode.jsonc"

  set_global '{"amplitude": {"host": "eu"}, "modules": {"amplitude": false}}'
  run bash "${INIT}" "${PROJECT}"
  assert_success

  [ ! -f "${PROJECT}/.opencode/amplitude-eu.mcp.json" ]
  run python3 -c '
import json, sys
print(sorted(json.load(open(sys.argv[1]))["mcp"]))
' "${PROJECT}/opencode.jsonc"
  assert_output "['other']"
}

# ── module declarations ──────────────────────────────────────────────────────

@test "mcp.dynamic.json claims the amplitude server-key prefix" {
  [ -f "${MODULE_DIR}/mcp.dynamic.json" ]
  run python3 -c '
import json, sys
print(json.load(open(sys.argv[1]))["prefixes"])
' "${MODULE_DIR}/mcp.dynamic.json"
  assert_output --partial "amplitude"
}

@test "external-modules.json declares the two builder-skills groups" {
  # Two alias entries share one clone: the group is the granularity the
  # vendoring mechanism offers, so each one maps a whole group directory.
  [ -f "${MODULE_DIR}/external-modules.json" ]
  run python3 -c '
import json, sys
mods = json.load(open(sys.argv[1]))
assert sorted(mods) == ["amplitude-analytics-skills", "amplitude-engineering-skills"], mods
for name, entry in mods.items():
    assert entry["url"].endswith("amplitude/builder-skills.git"), entry
assert mods["amplitude-analytics-skills"]["paths"]["skills"] == "analytics-skills/skills"
assert mods["amplitude-engineering-skills"]["paths"]["skills"] == "engineering-skills/skills"
print("OK")
' "${MODULE_DIR}/external-modules.json"
  assert_output "OK"
}

@test "docs.md declares the module page and its MCP capability" {
  [ -f "${MODULE_DIR}/docs.md" ]
  run head -1 "${MODULE_DIR}/docs.md"
  assert_output "---"
  run grep -q '^description: ' "${MODULE_DIR}/docs.md"
  assert_success
  run grep -q '^mcps:' "${MODULE_DIR}/docs.md"
  assert_success
  run grep -q '^  amplitude: ' "${MODULE_DIR}/docs.md"
  assert_success
  run grep -q 'amplitude.host' "${MODULE_DIR}/docs.md"
  assert_success
}
