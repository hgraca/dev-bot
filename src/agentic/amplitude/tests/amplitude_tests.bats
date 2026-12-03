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
# `modules.amplitude` is the only switch. On, the server is emitted with no
# `enabled`, so the harness default applies — a def that declares one inherits a
# stale value from the config on opencode v1 and could never flip it back. Off,
# init retires what it wrote.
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
set_dist() { printf '%s\n' "$1" >"${DEV_BOT_ROOT}/.devbot.global.dist.jsonc"; }

# The module is the switch: every emission test opts in unless it is testing the
# off path, so the opt-in is stated once rather than repeated in one JSON blob.
enable_module() { set_global '{"modules": {"amplitude": true}}'; }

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

@test "an opted-in module registers the US server enabled when no host is configured" {
  # US is the module's default; an unset host must not leave the project without
  # a server, and must not fall through to the EU one.
  enable_module

  run bash "${INIT}" "${PROJECT}"
  assert_success

  [ -f "${PROJECT}/.opencode/amplitude-us.mcp.json" ]
  run entry "${PROJECT}/.opencode/amplitude-us.mcp.json" "amplitude-us"
  assert_output "{\"type\": \"remote\", \"url\": \"${US_URL}\"}"
}

@test "maps amplitude.host to the region's host" {
  # `enabled` left the config, not `host`: the region still has to be selectable.
  set_global '{"modules": {"amplitude": true}, "amplitude": {"host": "eu"}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  run entry "${PROJECT}/.opencode/amplitude-eu.mcp.json" "amplitude-eu"
  assert_output "{\"type\": \"remote\", \"url\": \"${EU_URL}\"}"
}

@test "an explicit us host matches the unset default" {
  set_global '{"modules": {"amplitude": true}, "amplitude": {"host": "us"}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  run entry "${PROJECT}/.opencode/amplitude-us.mcp.json" "amplitude-us"
  assert_output "{\"type\": \"remote\", \"url\": \"${US_URL}\"}"
}

@test "each region gets its own server key, so the credentials cannot collide" {
  # opencode keys MCP auth by server name: one shared `amplitude` key would let a
  # US project overwrite an EU project's token (or leave one unauthorised).
  set_global '{"modules": {"amplitude": true}, "amplitude": {"host": "eu"}}'
  run bash "${INIT}" "${PROJECT}"
  assert_success
  local eu_key
  eu_key="$(python3 -c 'import json,sys; print(sorted(json.load(open(sys.argv[1]))))' "${PROJECT}/.opencode/amplitude-eu.mcp.json")"

  set_global '{"modules": {"amplitude": true}, "amplitude": {"host": "us"}}'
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
  enable_module

  run bash "${INIT}" "${PROJECT}"
  assert_success

  run python3 -c '
import json, sys
m = json.load(open(sys.argv[1]))["mcp"]["amplitude-us"]
assert m["type"] == "http", m
assert "command" not in m, m
assert "env" not in m, m
assert "oauth" not in m, m
# No `enabled` on purpose: on opencode v1 a def that declares it
# inherits the stale value already in the config.
assert "enabled" not in m, m
print("SHAPE:OK")
' "${PROJECT}/.agents/mcp-runtime/amplitude-us.json"
  assert_success
  assert_output --partial "SHAPE:OK"
}

@test "the claudecode manifest wires an opted-in module's server" {
  # Claude Code has no per-server switch, so an enabled module must be wired
  # rather than omitted: omitting it is what a disabled server looks like there.
  enable_module
  set_project '{"harness": "claudecode"}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  run python3 -c '
import json, sys
data = json.load(open(sys.argv[1]))["mcpServers"]["amplitude-us"]
print(sorted(data), data["type"], data["url"])
' "${PROJECT}/.claude/amplitude-us.mcp.json"
  assert_output "['type', 'url'] http ${US_URL}"
}

# ── precedence ───────────────────────────────────────────────────────────────

@test "a project host overrides the global one" {
  set_global '{"modules": {"amplitude": true}, "amplitude": {"host": "eu"}}'
  set_project '{"amplitude": {"host": "us"}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  run entry "${PROJECT}/.opencode/amplitude-us.mcp.json" "amplitude-us"
  assert_output --partial "\"url\": \"${US_URL}\""
}

@test "a project module flag overrides the global one" {
  # The switch is the `modules` map on both sides, so the project can turn on
  # what the machine disables — the same precedence every other module has.
  set_global '{"modules": {"amplitude": false}}'
  set_project '{"modules": {"amplitude": true}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  [ -f "${PROJECT}/.opencode/amplitude-us.mcp.json" ]
}

@test "a project can disable what the global config enables" {
  set_global '{"modules": {"amplitude": true}}'
  set_project '{"modules": {"amplitude": false}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  [ ! -e "${PROJECT}/.opencode" ]
  [ ! -e "${PROJECT}/.claude" ]
}

@test "a stray amplitude.enabled no longer turns the server on" {
  # The key was removed from the config; a leftover one must not look like it
  # still works, or a user keeps editing a setting that does nothing.
  set_global '{"modules": {"amplitude": false}, "amplitude": {"host": "eu", "enabled": true}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  [ ! -e "${PROJECT}/.opencode" ]
}

# ── invalid / absent ─────────────────────────────────────────────────────────

@test "rejects an unknown region instead of building a broken URL" {
  # The wrong host does not fail loudly at call time — OAuth fails and the
  # client lists no projects — so init has to catch the typo.
  set_global '{"modules": {"amplitude": true}, "amplitude": {"host": "apac"}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  [ ! -e "${PROJECT}/.opencode" ]
  assert_output --partial "not a known region"
}

@test "prunes the manifest and registered key when the region becomes invalid" {
  set_global '{"modules": {"amplitude": true}, "amplitude": {"host": "eu"}}'
  run bash "${INIT}" "${PROJECT}"
  assert_success

  printf '{\n  "mcp": {\n    "amplitude-eu": { "type": "remote", "url": "x" },\n    "other": { "type": "remote", "url": "y" }\n  }\n}\n' \
    >"${PROJECT}/opencode.jsonc"

  set_global '{"modules": {"amplitude": true}, "amplitude": {"host": "apac"}}'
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

@test "a name the config never mentions takes the shipped default" {
  # The dist ships the module off, and a machine that has not reconciled its
  # config yet must not be provisioned with a server by accident.
  set_dist '{"modules": {"amplitude": false}}'

  run bash "${INIT}" "${PROJECT}"
  assert_success

  [ ! -e "${PROJECT}/.opencode" ]
}

@test "prunes the manifest and registered key when the module is disabled" {
  # A fresh project proves nothing: the branch could be missing its retire call
  # and still write nothing. The documented promise is that disabling prunes
  # what a previous run wrote, so this test starts from a registered server.
  enable_module
  run bash "${INIT}" "${PROJECT}"
  assert_success
  [ -f "${PROJECT}/.opencode/amplitude-us.mcp.json" ]

  printf '{\n  "mcp": {\n    "amplitude-us": { "type": "remote", "url": "x" },\n    "other": { "type": "remote", "url": "y" }\n  }\n}\n' \
    >"${PROJECT}/opencode.jsonc"

  set_global '{"modules": {"amplitude": false}}'
  run bash "${INIT}" "${PROJECT}"
  assert_success

  [ ! -f "${PROJECT}/.opencode/amplitude-us.mcp.json" ]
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

@test "ships the Get-e conventions skill with its references and lists it in docs.md" {
  local skill="${MODULE_DIR}/skills/amplitude-conventions"
  run grep -qx 'name: devbot:amplitude-conventions' "${skill}/SKILL.md"
  assert_success
  for ref in reusable-patterns charts verification; do
    [ -f "${skill}/references/${ref}.md" ]
  done
  run grep -qx 'skills: \["amplitude", "amplitude-conventions"\]' "${MODULE_DIR}/docs.md"
  assert_success
}
