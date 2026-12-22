#!/usr/bin/env bats
# =============================================================================
# src/tools/devbot-cli/tests/project_for_path_tests.bats
# Tests for the project-for-path tool: owner resolution over the global
# `projects` registry and the owner's effective (project-first) config.
# =============================================================================

setup() {
  bats_require_minimum_version 1.5.0
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../../.." && pwd)"
  TOOL="${PROJECT_ROOT}/src/tools/devbot-cli/tools/project-for-path.mcp.sh"

  SANDBOX="$(mktemp -d)"
  A="${SANDBOX}/proj-a"
  B="${A}/nested-b"
  UNREGISTERED="${SANDBOX}/outside"
  GLOBAL="${SANDBOX}/global.jsonc"
  mkdir -p "${A}/src" "${B}/src" "${UNREGISTERED}"

  cat > "${GLOBAL}" <<EOF
{
  "workspace": { "type": "repo", "commit_memory": true, "workflow": "worktrees" },
  "datasources": { "catalogue-a": { "type": "mysql" } },
  "modules": { "qmd": false, "signoz": true },
  "projects": ["${A}", "${B}"]
}
EOF

  printf '{ "workspace": { "workflow": "trunk" }, "datasources": ["db-b"], "modules": { "signoz": false } }\n' \
    > "${B}/.devbot.project.jsonc"
}

teardown() {
  rm -rf "${SANDBOX}" 2>/dev/null || true
}

run_tool() {
  run bash "${TOOL}" "$@" --global-config "${GLOBAL}"
}

@test "project-for-path: resolves a nested path to the longest registered project" {
  run_tool "${B}/src/file.ts" --json

  assert_success
  assert_equal "$(jq -r .path <<< "${output}")" "${B}"
  assert_equal "$(jq -r .name <<< "${output}")" "nested-b"
}

@test "project-for-path: resolves a path in the parent project to the parent" {
  run_tool "${A}/src/file.ts" --json

  assert_success
  assert_equal "$(jq -r .path <<< "${output}")" "${A}"
}

@test "project-for-path: resolves a registered project name from inside another project" {
  cd "${B}" || return 1
  run_tool "proj-a" --json
  cd "${SANDBOX}" || return 1

  assert_success
  assert_equal "$(jq -r .path <<< "${output}")" "${A}"
}

@test "project-for-path: resolves a bare existing file name in the cwd" {
  touch "${B}/marker.txt"
  cd "${B}" || return 1
  run_tool "marker.txt" --json
  cd "${SANDBOX}" || return 1

  assert_success
  assert_equal "$(jq -r .path <<< "${output}")" "${B}"
}

@test "project-for-path: resolves a registered project name with a trailing separator" {
  cd "${B}" || return 1
  run_tool "proj-a/" --json
  cd "${SANDBOX}" || return 1

  assert_success
  assert_equal "$(jq -r .path <<< "${output}")" "${A}"
}

@test "project-for-path: fails loudly on an unknown project name" {
  cd "${B}" || return 1
  run_tool "not-registered" --json
  cd "${SANDBOX}" || return 1

  assert_failure 2
  assert_output --partial "no such directory and no registered project name"
}

@test "project-for-path: fails when a registered project directory is missing" {
  local gone="${SANDBOX}/gone-project"
  local cfg="${SANDBOX}/gone-global.jsonc"
  printf '{ "projects": ["%s"] }\n' "${gone}" > "${cfg}"

  run bash "${TOOL}" "gone-project" --json --global-config "${cfg}"

  assert_failure 2
  assert_output --partial "no such project directory"
}

@test "project-for-path: maps an unregistered path to exit 3" {
  run_tool "${UNREGISTERED}/file.ts" --json

  assert_failure 3
  assert_output --partial "no registered project contains"
}

@test "project-for-path: reports the owner's project-first config with global fallback" {
  run_tool "${B}/src/file.ts" --json

  assert_success
  assert_equal "$(jq -r .config.workflow <<< "${output}")" "trunk"
  assert_equal "$(jq -r .config.commit_memory <<< "${output}")" "true"
  assert_equal "$(jq -r '.config.datasources[0]' <<< "${output}")" "db-b"
  assert_equal "$(jq -r '.config.modules.signoz' <<< "${output}")" "false"
  assert_equal "$(jq -r .config.devbot_dir <<< "${output}")" ".agents"
}

@test "project-for-path: modules merge per key, the project value winning" {
  run_tool "${B}/src/file.ts" --json

  assert_success
  assert_equal "$(jq -r '.config.modules.qmd' <<< "${output}")" "false"
  assert_equal "$(jq -r '.config.modules.signoz' <<< "${output}")" "false"
}

@test "project-for-path: datasources is the owner's selection, never the global catalogue" {
  run_tool "${A}/src/file.ts" --json
  assert_success
  assert_equal "$(jq -c '.config.datasources' <<< "${output}")" "[]"

  printf '{ "datasources": [] }\n' > "${A}/.devbot.project.jsonc"
  run_tool "${A}/src/file.ts" --key datasources
  assert_success
  assert_output "[]"
}

@test "project-for-path: a polyrepo session's child reads modules and datasources from the polyrepo" {
  local poly="${SANDBOX}/poly"
  local cfg="${SANDBOX}/poly-global.jsonc"
  mkdir -p "${poly}"
  printf '{ "workspace": { "type": "polyrepo" }, "datasources": ["db-poly"], "modules": { "signoz": true } }\n' \
    > "${poly}/.devbot.project.jsonc"
  printf '{ "projects": ["%s", "%s"] }\n' "${poly}" "${A}" > "${cfg}"
  printf '{ "datasources": ["db-child"], "modules": { "signoz": false } }\n' \
    > "${A}/.devbot.project.jsonc"

  run bash "${TOOL}" "${A}/src/file.ts" --json --global-config "${cfg}" --session-root "${poly}"

  assert_success
  assert_equal "$(jq -r '.config.datasources[0]' <<< "${output}")" "db-poly"
  assert_equal "$(jq -r '.config.modules.signoz' <<< "${output}")" "true"
}

@test "project-for-path: a session outside the polyrepo keeps the child's own config" {
  local poly="${SANDBOX}/poly"
  local cfg="${SANDBOX}/poly-global.jsonc"
  mkdir -p "${poly}"
  printf '{ "workspace": { "type": "polyrepo" }, "datasources": ["db-poly"], "modules": { "signoz": true } }\n' \
    > "${poly}/.devbot.project.jsonc"
  printf '{ "projects": ["%s", "%s"] }\n' "${poly}" "${A}" > "${cfg}"
  printf '{ "datasources": ["db-child"], "modules": { "signoz": false } }\n' \
    > "${A}/.devbot.project.jsonc"

  run bash "${TOOL}" "${A}/src/file.ts" --json --global-config "${cfg}" --session-root "${A}"

  assert_success
  assert_equal "$(jq -r '.config.datasources[0]' <<< "${output}")" "db-child"
  assert_equal "$(jq -r '.config.modules.signoz' <<< "${output}")" "false"
}

@test "project-for-path: --key prints one resolved value" {
  run_tool "${B}/src/file.ts" --key workflow
  assert_success
  assert_output "trunk"

  run_tool "${B}/src/file.ts" --key commit_memory
  assert_success
  assert_output "true"
}

@test "project-for-path: reports allow_force_push, false by default" {
  run_tool "${A}/src/file.ts" --key allow-force-push
  assert_success
  assert_output "false"
}

@test "project-for-path: allow_force_push resolves project-first with a global fallback" {
  printf '{ "workspace": { "allow_force_push": true }, "projects": ["%s", "%s"] }\n' \
    "${A}" "${B}" > "${SANDBOX}/global-forced.jsonc"
  run bash "${TOOL}" "${A}/src/file.ts" --key allow_force_push --global-config "${SANDBOX}/global-forced.jsonc"
  assert_success
  assert_output "true"

  # An explicit project false beats a global true — the precedence every key follows.
  printf '{ "workspace": { "allow_force_push": false } }\n' > "${A}/.devbot.project.jsonc"
  run bash "${TOOL}" "${A}/src/file.ts" --key allow_force_push --global-config "${SANDBOX}/global-forced.jsonc"
  assert_success
  assert_output "false"
}

@test "project-for-path: the retired worktrees key is no longer read" {
  printf '{ "worktrees": false, "datasources": ["db-b"] }\n' > "${B}/.devbot.project.jsonc"

  run_tool "${B}/src/file.ts" --key workflow
  assert_success
  assert_output "worktrees"
}

@test "project-for-path: reports the workspace type, default repo" {
  run_tool "${A}/src/file.ts" --key type
  assert_success
  assert_output "repo"

  printf '{ "workspace": { "type": "polyrepo" } }\n' > "${B}/.devbot.project.jsonc"
  run_tool "${B}/src/file.ts" --key type
  assert_success
  assert_output "polyrepo"
}

@test "project-for-path: renders a markdown table by default" {
  run_tool "${B}/src/file.ts"

  assert_success
  assert_output --partial "## Owning project"
  assert_output --partial "| workflow | trunk |"
  assert_output --partial "| allow_force_push | false |"
  assert_output --partial "| datasources | db-b |"
}

@test "project-for-path: fails with usage when no path is given" {
  run_tool

  assert_failure 2
  assert_output --partial "<path> is required"
}

@test "project-for-path: fails on an unknown --key" {
  run_tool "${B}/src/file.ts" --key nope

  assert_failure 2
  assert_output --partial "unknown key"
}

# ── Live MCP server state ────────────────────────────────────────────────────

@test "project-for-path: reports live MCP state from the harness config above the owner" {
  cat > "${A}/opencode.jsonc" <<'JSONC'
{
  // wired but not started
  "mcp": {
    "atlassian": { "type": "remote", "enabled": false },
    "datasources": { "type": "local", "command": ["x"] }
  }
}
JSONC

  run_tool "${B}/src/file.ts" --key mcps
  assert_success
  assert_equal "$(jq -r .atlassian <<< "${output}")" "disabled"
  assert_equal "$(jq -r .datasources <<< "${output}")" "enabled"
}

@test "project-for-path: reads a v2 config's servers nested under mcp.servers" {
  cat > "${A}/opencode.jsonc" <<'JSONC'
{
  "mcp": {
    "servers": {
      "atlassian": { "type": "remote", "url": "x" },
      "figma": { "type": "remote", "url": "y", "disabled": true }
    }
  }
}
JSONC

  run_tool "${B}/src/file.ts" --key mcps
  assert_success
  assert_equal "$(jq -r .atlassian <<< "${output}")" "enabled"
  # v2 spells the switch the other way round: `disabled: true`.
  assert_equal "$(jq -r .figma <<< "${output}")" "disabled"
  # The container key must never be reported as a server of its own.
  assert_equal "$(jq -r 'has("servers")' <<< "${output}")" "false"
}

@test "project-for-path: a non-boolean v2 disabled flag is reported, not read as on" {
  cat > "${A}/opencode.jsonc" <<'JSONC'
{ "mcp": { "servers": { "figma": { "disabled": "true" } } } }
JSONC

  run_tool "${B}/src/file.ts" --key mcps
  assert_failure 2
  assert_output --partial "non-boolean \`disabled\`"
}

@test "project-for-path: a v2 disabled:false reads as enabled" {
  cat > "${A}/opencode.jsonc" <<'JSONC'
{ "mcp": { "servers": { "figma": { "disabled": false } } } }
JSONC

  run_tool "${B}/src/file.ts" --key mcps
  assert_success
  # The one input a truthy check would get wrong: re-enabling persists false.
  assert_equal "$(jq -r .figma <<< "${output}")" "enabled"
}

@test "project-for-path: a malformed v2 mcp.servers is an error, not a v1 map" {
  cat > "${A}/opencode.jsonc" <<'JSONC'
{ "mcp": { "servers": "bad", "figma": { "type": "remote" } } }
JSONC

  run_tool "${B}/src/file.ts" --key mcps
  assert_failure 2
  # Falling back to the v1 reading would report `figma` from a config that is
  # simply broken, which is worse than reporting nothing.
  assert_output --partial "\`mcp.servers\` is not an object"
}

@test "project-for-path: a v2 config with an empty servers map reports no servers" {
  printf '{ "mcp": { "servers": {} } }\n' > "${A}/opencode.jsonc"

  run_tool "${B}/src/file.ts" --key mcps
  assert_success
  assert_output "{}"
}

@test "project-for-path: reports claudecode .mcp.json entries as enabled" {
  printf '{ "mcpServers": { "atlassian": { "type": "http", "url": "x" } } }\n' > "${A}/.mcp.json"

  run_tool "${B}/src/file.ts" --key mcps
  assert_success
  assert_equal "$(jq -r .atlassian <<< "${output}")" "enabled"
}

@test "project-for-path: reports no MCP servers when no harness config exists" {
  run_tool "${A}/src/file.ts" --key mcps
  assert_success
  assert_output "{}"
}

@test "project-for-path: renders the MCP row in the markdown table" {
  cat > "${A}/opencode.jsonc" <<'JSONC'
{ "mcp": { "atlassian": { "enabled": false } } }
JSONC

  run_tool "${B}/src/file.ts"
  assert_success
  assert_output --partial "| mcps | atlassian:disabled |"
}

@test "project-for-path: the nearest config wins and its ancestors do not leak" {
  cat > "${A}/opencode.jsonc" <<'JSONC'
{ "mcp": { "parent-only": { "enabled": true }, "atlassian": { "enabled": false } } }
JSONC
  cat > "${B}/opencode.jsonc" <<'JSONC'
{ "mcp": { "atlassian": { "enabled": true } } }
JSONC

  run_tool "${B}/src/file.ts" --key mcps
  assert_success
  assert_equal "$(jq -r .atlassian <<< "${output}")" "enabled"
  assert_equal "$(jq -r 'has("parent-only")' <<< "${output}")" "false"
}

@test "project-for-path: --session-root reads the live checkout, not the owner's" {
  cat > "${A}/opencode.jsonc" <<'JSONC'
{ "mcp": { "atlassian": { "enabled": false } } }
JSONC
  mkdir -p "${SANDBOX}/session"
  cat > "${SANDBOX}/session/opencode.jsonc" <<'JSONC'
{ "mcp": { "atlassian": { "enabled": true } } }
JSONC

  run bash "${TOOL}" "${A}/src/file.ts" --key mcps \
    --session-root "${SANDBOX}/session" --global-config "${GLOBAL}"
  assert_success
  assert_equal "$(jq -r .atlassian <<< "${output}")" "enabled"
}

@test "project-for-path: reads both harness shapes, opencode authoritative per server" {
  cat > "${A}/opencode.jsonc" <<'JSONC'
{ "mcp": { "atlassian": { "enabled": false } } }
JSONC
  printf '{ "mcpServers": { "atlassian": { "url": "x" }, "claude-only": { "url": "y" } } }\n' \
    > "${A}/.mcp.json"

  run_tool "${A}/src/file.ts" --json
  assert_success
  assert_equal "$(jq -r '.config.mcps.atlassian' <<< "${output}")" "disabled"
  assert_equal "$(jq -r '.config.mcps."claude-only"' <<< "${output}")" "enabled"
  assert_output --partial "opencode.jsonc"
  assert_output --partial ".mcp.json"
}

@test "project-for-path: a malformed config is reported, never collapsed to empty" {
  printf '{ "mcp": ' > "${A}/opencode.jsonc"
  printf '{ "mcpServers": { "atlassian": { "url": "x" } } }\n' > "${A}/.mcp.json"

  run_tool "${A}/src/file.ts" --json
  assert_success
  assert_equal "$(jq -r '.config.mcps.atlassian' <<< "${output}")" "enabled"
  run grep -qF 'opencode.jsonc' <<< "$(jq -r '.config.mcps_errors[0]' <<< "${output}")"
  assert_success
}

@test "project-for-path: the table distinguishes an empty config from a missing one" {
  cat > "${A}/opencode.jsonc" <<'JSONC'
{ "mcp": {} }
JSONC

  run_tool "${A}/src/file.ts"
  assert_success
  assert_output --partial "config found, no MCP servers declared"
  assert_output --partial "| mcps source | ${A}/opencode.jsonc |"
}

@test "project-for-path: --session-root is read directly, never walked upward" {
  mkdir -p "${SANDBOX}/session/empty"
  cat > "${SANDBOX}/session/opencode.jsonc" <<'JSONC'
{ "mcp": { "atlassian": { "enabled": true } } }
JSONC

  # The empty subdir has no config of its own: walking would find the parent's.
  run bash "${TOOL}" "${A}/src/file.ts" --key mcps \
    --session-root "${SANDBOX}/session/empty" --global-config "${GLOBAL}"
  assert_success
  assert_output "{}"
}

@test "project-for-path: a non-object mcp map is reported, not crashed" {
  printf '{ "mcp": ["atlassian"] }\n' > "${A}/opencode.jsonc"

  run_tool "${A}/src/file.ts" --key mcps_errors
  assert_success
  assert_output --partial '`mcp` is not an object'
}

@test "project-for-path: a non-object mcpServers map is reported, not iterated" {
  printf '{ "mcpServers": [{ "atlassian": {} }] }\n' > "${A}/.mcp.json"

  run_tool "${A}/src/file.ts" --key mcps_errors
  assert_success
  assert_output --partial '`mcpServers` is not an object'
}

@test "project-for-path: --key mcps fails loudly when the config is unreadable" {
  printf 'not json at all' > "${A}/opencode.jsonc"

  run_tool "${A}/src/file.ts" --key mcps
  assert_failure 2
  assert_output --partial "cannot read the harness MCP config"
}

@test "project-for-path: --key accepts the dashed alias of a snake_case key" {
  printf '{ "mcp": ["atlassian"] }\n' > "${A}/opencode.jsonc"

  run_tool "${A}/src/file.ts" --key mcps-errors
  assert_success
  assert_output --partial '`mcp` is not an object'
}

@test "project-for-path: the Rovo endpoint matches the atlassian module manifest" {
  local from_tool from_manifest

  from_tool="$(grep -o 'https://mcp\.atlassian\.com[^"]*' "${TOOL}" | head -1)"
  from_manifest="$(python3 -c "
import json
print(json.load(open('${PROJECT_ROOT}/src/agentic/atlassian/mcp.json'))['mcp']['atlassian']['url'])
")"

  # The resolver matches servers by this literal. If the endpoint moves and only
  # the manifest follows, every project reports `missing` and the gates ask the
  # user to enable a server that is already there.
  assert_equal "$from_tool" "$from_manifest"
}

# ── Atlassian server resolved by endpoint ────────────────────────────────────
# The server's key is a local label, not the integration's identity: opencode
# stores OAuth credentials per server *name*, so a project needing a second Jira
# account registers the same endpoint under a second name.

ROVO="https://mcp.atlassian.com/v2/mcp"

@test "project-for-path: resolves the Atlassian server under a renamed key" {
  cat > "${A}/opencode.jsonc" <<JSONC
{ "mcp": { "servers": { "atlassian-wedding": { "type": "remote", "url": "${ROVO}" } } } }
JSONC

  run_tool "${A}/src/file.ts" --key atlassian_server
  assert_success
  assert_equal "$(jq -r .name <<< "${output}")" "atlassian-wedding"
  assert_equal "$(jq -r .state <<< "${output}")" "enabled"
}

@test "project-for-path: a reinit stub beside the live server does not win" {
  # The shape a reinit leaves behind: the module re-registers its canonical
  # name as a disabled stub even though the live server carries another name.
  cat > "${A}/opencode.jsonc" <<JSONC
{ "mcp": { "servers": {
  "atlassian": { "type": "remote", "url": "${ROVO}", "disabled": true },
  "atlassian-wedding": { "type": "remote", "url": "${ROVO}", "disabled": false }
} } }
JSONC

  run_tool "${A}/src/file.ts" --key atlassian_server
  assert_success
  assert_equal "$(jq -r .name <<< "${output}")" "atlassian-wedding"
  assert_equal "$(jq -r .state <<< "${output}")" "enabled"
}

@test "project-for-path: a disabled Atlassian server reads disabled, not missing" {
  cat > "${A}/opencode.jsonc" <<JSONC
{ "mcp": { "servers": { "atlassian": { "type": "remote", "url": "${ROVO}", "disabled": true } } } }
JSONC

  run_tool "${A}/src/file.ts" --key atlassian_server
  assert_success
  assert_equal "$(jq -r .name <<< "${output}")" "atlassian"
  assert_equal "$(jq -r .state <<< "${output}")" "disabled"
}

@test "project-for-path: several disabled Atlassian servers name none" {
  # Naming one would pick the canonical stub (`atlassian` sorts first), and
  # enabling that is how a project lands back on the shared account.
  cat > "${A}/opencode.jsonc" <<JSONC
{ "mcp": { "servers": {
  "atlassian": { "type": "remote", "url": "${ROVO}", "disabled": true },
  "atlassian-wedding": { "type": "remote", "url": "${ROVO}", "disabled": true }
} } }
JSONC

  run_tool "${A}/src/file.ts" --key atlassian_server
  assert_success
  assert_equal "$(jq -r .name <<< "${output}")" "null"
  assert_equal "$(jq -r .state <<< "${output}")" "disabled"
  assert_equal "$(jq -r '.candidates | join(",")' <<< "${output}")" "atlassian,atlassian-wedding"
}

@test "project-for-path: an unreadable server flag reads error, not disabled" {
  cat > "${A}/opencode.jsonc" <<JSONC
{ "mcp": { "servers": { "atlassian-wedding": { "type": "remote", "url": "${ROVO}", "disabled": "false" } } } }
JSONC

  run_tool "${A}/src/file.ts" --key atlassian_server
  assert_success
  # "enable it" is the wrong instruction for a typo in the config.
  assert_equal "$(jq -r .state <<< "${output}")" "error"
  assert_equal "$(jq -r .name <<< "${output}")" "atlassian-wedding"
}

@test "project-for-path: a Claude entry does not mask an invalid opencode flag" {
  cat > "${A}/opencode.jsonc" <<JSONC
{ "mcp": { "servers": { "atlassian-wedding": { "type": "remote", "url": "${ROVO}", "disabled": "false" } } } }
JSONC
  printf '{ "mcpServers": { "atlassian-wedding": { "type": "http", "url": "%s" } } }\n' \
    "${ROVO}" > "${A}/.mcp.json"

  run_tool "${A}/src/file.ts" --key atlassian_server
  assert_success
  # opencode is authoritative for a name it declares, so the duplicate must not
  # promote the errored entry to enabled.
  assert_equal "$(jq -r .state <<< "${output}")" "error"

  run_tool "${A}/src/file.ts" --json
  assert_success
  assert_equal "$(jq -r '.config.mcps | has("atlassian-wedding")' <<< "${output}")" "false"
}

@test "project-for-path: --key atlassian_server fails loudly when the config is unreadable" {
  printf 'not json at all' > "${A}/opencode.jsonc"

  run_tool "${A}/src/file.ts" --key atlassian_server
  # Reporting `missing` would read as "no Atlassian server configured".
  assert_failure 2
  assert_output --partial "cannot read the harness MCP config"
}

@test "project-for-path: renders several disabled servers as a candidate list" {
  cat > "${A}/opencode.jsonc" <<JSONC
{ "mcp": { "servers": {
  "atlassian": { "type": "remote", "url": "${ROVO}", "disabled": true },
  "atlassian-wedding": { "type": "remote", "url": "${ROVO}", "disabled": true }
} } }
JSONC

  run_tool "${A}/src/file.ts"
  assert_success
  assert_output --partial "| atlassian server | disabled (atlassian, atlassian-wedding) |"
}

@test "project-for-path: a server at another endpoint is not the Atlassian server" {
  cat > "${A}/opencode.jsonc" <<'JSONC'
{ "mcp": { "servers": { "jira": { "type": "remote", "url": "https://jira.example.com/mcp" } } } }
JSONC

  run_tool "${A}/src/file.ts" --key atlassian_server
  assert_success
  # Matching the first server would call any MCP server the Atlassian one.
  assert_equal "$(jq -r .state <<< "${output}")" "missing"
  assert_equal "$(jq -r .name <<< "${output}")" "null"
}

@test "project-for-path: two enabled Atlassian servers are ambiguous, never a guess" {
  cat > "${A}/opencode.jsonc" <<JSONC
{ "mcp": { "servers": {
  "atlassian": { "type": "remote", "url": "${ROVO}" },
  "atlassian-wedding": { "type": "remote", "url": "${ROVO}" }
} } }
JSONC

  run_tool "${A}/src/file.ts" --key atlassian_server
  assert_success
  # Picking either would file the ticket against the wrong site.
  assert_equal "$(jq -r .state <<< "${output}")" "ambiguous"
  assert_equal "$(jq -r .name <<< "${output}")" "null"
  assert_equal "$(jq -r '.candidates | join(",")' <<< "${output}")" "atlassian,atlassian-wedding"
}

@test "project-for-path: an endpoint written with a trailing slash still matches" {
  cat > "${A}/opencode.jsonc" <<'JSONC'
{ "mcp": { "servers": { "atlassian": { "type": "remote", "url": "https://mcp.atlassian.com/v2/mcp/" } } } }
JSONC

  run_tool "${A}/src/file.ts" --key atlassian_server
  assert_success
  assert_equal "$(jq -r .state <<< "${output}")" "enabled"
}

@test "project-for-path: resolves the Atlassian server from .mcp.json too" {
  cat > "${A}/.mcp.json" <<JSONC
{ "mcpServers": { "atlassian": { "type": "http", "url": "${ROVO}" } } }
JSONC

  run_tool "${A}/src/file.ts" --key atlassian_server
  assert_success
  assert_equal "$(jq -r .name <<< "${output}")" "atlassian"
  assert_equal "$(jq -r .state <<< "${output}")" "enabled"
}

@test "project-for-path: renders the Atlassian server row in the markdown table" {
  cat > "${A}/opencode.jsonc" <<JSONC
{ "mcp": { "servers": { "atlassian-wedding": { "type": "remote", "url": "${ROVO}" } } } }
JSONC

  run_tool "${A}/src/file.ts"
  assert_success
  assert_output --partial "| atlassian server | atlassian-wedding:enabled |"
}

@test "project-for-path: a --session-root that is not a directory fails" {
  run bash "${TOOL}" "${A}/src/file.ts" --key mcps \
    --session-root "${SANDBOX}/nope" --global-config "${GLOBAL}"
  assert_failure 2
  assert_output --partial "not a directory"

  run bash "${TOOL}" "${A}/src/file.ts" --key mcps \
    --session-root "${GLOBAL}" --global-config "${GLOBAL}"
  assert_failure 2
}

@test "project-for-path: the table labels a config error as an error" {
  printf '{ "mcp": ["atlassian"] }\n' > "${A}/opencode.jsonc"

  run_tool "${A}/src/file.ts"
  assert_success
  assert_output --partial "| mcps error |"
}

@test "project-for-path: an unknown key error echoes the input as typed" {
  run_tool "${A}/src/file.ts" --key nope-here
  assert_failure 2
  assert_output --partial "unknown key 'nope-here'"
}

@test "project-for-path: mcps keys are sorted regardless of config order" {
  cat > "${A}/opencode.jsonc" <<'JSONC'
{ "mcp": { "zeta": { "enabled": true }, "alpha": { "enabled": true } } }
JSONC

  run_tool "${A}/src/file.ts" --key mcps
  assert_success
  assert_equal "$(jq -r 'keys_unsorted | join(",")' <<< "${output}")" "alpha,zeta"
}

@test "project-for-path: a multi-line parse error stays on one table row" {
  printf '{ "mcp": { "a": } }\n' > "${A}/opencode.jsonc"

  run_tool "${A}/src/file.ts"
  assert_success
  assert_equal "$(grep -c '^| mcps error |' <<< "${output}")" "1"
}

@test "project-for-path: a pipe in a table value is escaped, not breaking the row" {
  mkdir -p "${SANDBOX}/pip|ed"
  printf '{ "mcp": { "a|b": { "enabled": true } } }\n' > "${SANDBOX}/pip|ed/opencode.jsonc"

  run bash "${TOOL}" "${A}/src/file.ts" --session-root "${SANDBOX}/pip|ed" \
    --global-config "${GLOBAL}"
  assert_success
  assert_output --partial 'a\|b:enabled'
}

@test "project-for-path: --json exposes MCP sources and errors as arrays" {
  printf '{ "mcp": { "atlassian": { "enabled": true } } }\n' > "${A}/opencode.jsonc"

  run_tool "${A}/src/file.ts" --json
  assert_success
  assert_equal "$(jq -r '.config.mcps_sources | type' <<< "${output}")" "array"
  assert_equal "$(jq -r '.config.mcps_sources[0]' <<< "${output}")" "${A}/opencode.jsonc"
  assert_equal "$(jq -r '.config.mcps_errors | type' <<< "${output}")" "array"
}

@test "project-for-path: a newline in a table value does not split the row" {
  printf '{ "workspace": { "workflow": "trunk\\nsecond-line" }, "datasources": [] }\n' > "${A}/.devbot.project.jsonc"

  run_tool "${A}/src/file.ts"
  assert_success
  assert_equal "$(grep -c '^| workflow |' <<< "${output}")" "1"
  assert_output --partial "| workflow | trunk second-line |"
}

@test "project-for-path: the unknown-key error shows the dashed spellings" {
  run_tool "${A}/src/file.ts" --key nope
  assert_failure 2
  assert_output --partial "mcps-errors"
  assert_output --partial "dashes map to underscores"
}

@test "project-for-path: a non-object server entry is reported, not dropped" {
  printf '{ "mcp": { "atlassian": "oops" } }\n' > "${A}/opencode.jsonc"

  run_tool "${A}/src/file.ts" --json
  assert_success
  assert_equal "$(jq -r '.config.mcps | has("atlassian")' <<< "${output}")" "false"
  assert_output --partial 'server `atlassian` is not an object'
}

@test "project-for-path: a null or empty mcp map is an error, not an empty config" {
  for value in 'null' '[]'; do
    printf '{ "mcp": %s }\n' "$value" > "${A}/opencode.jsonc"
    run_tool "${A}/src/file.ts" --key mcps_errors
    assert_success
    assert_output --partial '`mcp` is not an object'
  done
}

@test "project-for-path: a non-boolean enabled value is reported and skipped" {
  printf '{ "mcp": { "atlassian": { "enabled": "false" } } }\n' > "${A}/opencode.jsonc"

  run_tool "${A}/src/file.ts" --json
  assert_success
  assert_equal "$(jq -r '.config.mcps | has("atlassian")' <<< "${output}")" "false"
  assert_output --partial "non-boolean `enabled`"
}

@test "project-for-path: a null mcpServers map is an error, not an empty config" {
  printf '{ "mcpServers": null }\n' > "${A}/.mcp.json"

  run_tool "${A}/src/file.ts" --key mcps_errors
  assert_success
  assert_output --partial '`mcpServers` is not an object'
}

@test "project-for-path: a non-object .mcp.json server entry is reported, not enabled" {
  printf '{ "mcpServers": { "atlassian": false } }\n' > "${A}/.mcp.json"

  run_tool "${A}/src/file.ts" --json
  assert_success
  assert_equal "$(jq -r '.config.mcps | has("atlassian")' <<< "${output}")" "false"
  assert_output --partial 'server `atlassian` is not an object'
}
