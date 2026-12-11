#!/usr/bin/env bats
# =============================================================================
# bin/tests/commands_tests.bats
# Tests for `devbot list <type>` — the agentic-artifact listing subcommand.
#
# Validates that:
#   - Each type (commands, agents, skills, hooks, mcps, tools) emits a
#     well-formed markdown table with aligned columns
#   - Types with descriptions (commands/agents/skills) include a Description
#     column; types without (hooks/mcps/tools) omit it
#   - The -a/--all flag is accepted (and --help / unknown args handled)
#   - Artifacts from disabled modules are excluded by default, included with --all
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  PROJECT_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  command -v python3 >/dev/null 2>&1 || skip "python3 not installed"

  # Isolate the global config: a test here overwrites it to change
  # disabled_modules, so give it a throwaway copy (seeded from the real one)
  # and point the code under test at it — never the developer's real config.
  # The real one is gitignored and install-generated, so a checkout built before
  # `create` copied it may have none: the dist fallback keeps this runnable.
  GLOBAL_CONFIG="$(mktemp "${TMPDIR:-/tmp}/devbot-global.XXXXXX")"
  if [[ -f "${PROJECT_ROOT}/.devbot.global.jsonc" ]]; then
    cp "${PROJECT_ROOT}/.devbot.global.jsonc" "${GLOBAL_CONFIG}"
  else
    # The runtime config is gitignored; seed the dist CI copies, so the module
    # set under test is the one CI runs rather than a hand-written subset.
    cp "${PROJECT_ROOT}/.devbot.global.dist.jsonc" "${GLOBAL_CONFIG}"
  fi
  export DEV_BOT_GLOBAL_CONFIG="${GLOBAL_CONFIG}"
}

teardown() {
  rm -f "${GLOBAL_CONFIG:-}"
  unset DEV_BOT_GLOBAL_CONFIG
}

# Validate a markdown table: header present, separator row, and aligned pipes.
# $1 = expected number of columns (2 or 3)
assert_well_formed_table() {
  python3 -c "
import sys, re
expected = int(sys.argv[1])
lines = sys.stdin.read().splitlines()
assert len(lines) >= 3, 'expected at least header, separator, and one row'
# every row has exactly expected+1 pipe delimiters
for i, l in enumerate(lines):
    n = l.count('|')
    assert n == expected + 1, f'row {i}: expected {expected+1} pipes, got {n}: {l!r}'
assert re.fullmatch(r'[| -]+', lines[1]), f'bad separator row: {lines[1]!r}'
positions = {tuple(i for i, c in enumerate(l) if c == '|') for l in lines}
assert len(positions) == 1, f'misaligned pipes: {positions}'
" "$1" <<< "$output"
}

@test "devbot list commands emits a table with a Description column" {
  run bash "$PROJECT_ROOT/bin/devbot" list commands
  [ "$status" -eq 0 ]

  assert_output --partial "| Command"
  assert_output --partial "| Description"
  assert_output --partial "| devbot:create-project-report"

  # find-db-performance-issues ships with the signoz module, which may be
  # disabled in the project config — only assert it when the module is enabled.
  local signoz_enabled
  signoz_enabled="$(python3 "$PROJECT_ROOT/src/_shared/read_jsonc.py" "$GLOBAL_CONFIG" modules signoz 2>/dev/null || echo "true")"
  if [[ "${signoz_enabled}" != "false" ]]; then
    assert_output --partial "| devbot:find-db-performance-issues"
  fi

  assert_well_formed_table 3
}

@test "devbot list agents emits a table with a Type and Description column" {
  run bash "$PROJECT_ROOT/bin/devbot" list agents
  [ "$status" -eq 0 ]

  assert_output --partial "| Agent"
  assert_output --partial "| Type"
  assert_output --partial "| Description"
  assert_output --partial "| teamlead"
  assert_output --partial "| architect"
  assert_output --partial "| primary"
  assert_output --partial "| subagent"

  assert_well_formed_table 4

  # primary rows must sort ahead of subagent rows within each module
  python3 -c "
import sys
lines = sys.stdin.read().splitlines()[2:]  # skip header + separator
seen_subagent = {}
for line in lines:
    cells = [c.strip() for c in line.split('|')[1:-1]]
    module, agent, typ = cells[0], cells[1], cells[2]
    if typ == 'subagent':
        seen_subagent[module] = True
    elif typ == 'primary':
        assert module not in seen_subagent, f'primary appears after subagent in module {module}'
" <<< "$output"
}

@test "devbot list skills emits a table with a Description column" {
  run bash "$PROJECT_ROOT/bin/devbot" list skills
  [ "$status" -eq 0 ]

  assert_output --partial "| Skill"
  assert_output --partial "| Description"
  assert_output --partial "| devbot:git-report"
  assert_output --partial "| devbot:make-plan"

  assert_well_formed_table 3
}

@test "devbot list hooks emits a table without a Description column" {
  run bash "$PROJECT_ROOT/bin/devbot" list hooks
  [ "$status" -eq 0 ]

  assert_output --partial "| Hook"
  refute_output --partial "| Description"
  assert_output --partial "guards"

  assert_well_formed_table 2
}

@test "devbot list mcps emits a table without a Description column" {
  # The memory-search engines (qmd / mdctx) are mutually exclusive via the
  # memory_search_provider key: only the ACTIVE one is listed. Pin one so the
  # assertion does not depend on the host's gitignored global config.
  export DEVBOT_MEMORY_SEARCH_PROVIDER=mdctx
  run bash "$PROJECT_ROOT/bin/devbot" list mcps
  [ "$status" -eq 0 ]

  assert_output --partial "| MCP"
  refute_output --partial "| Description"
  assert_output --partial "| mdctx"
  refute_output --partial "| qmd"

  assert_well_formed_table 2
}

@test "devbot list tools emits a table with a Description column" {
  # `list tools` enumerates the .agents/tools farm, which a linked worktree has
  # no copy of; CI seeds it with `devbot init`.
  [[ -d "${PROJECT_ROOT}/.agents/tools" ]] \
    || skip ".agents/tools farm is missing: run 'devbot init' to seed it"
  run bash "$PROJECT_ROOT/bin/devbot" list tools
  [ "$status" -eq 0 ]

  assert_output --partial "| Tool"
  assert_output --partial "| Description"
  assert_output --partial "| git-report"
  assert_output --partial "| tree"
  # A memory tool is always project-materialized (the memory module is
  # engine-independent). qmd's own tool is wired only when qmd is the active
  # engine, so asserting "| qmd" here would fail under the shipped mdctx default.
  assert_output --partial "| search-memories"
  assert_output --partial "Format markdown files with consistent formatting via prettier"
  # tools not wired into .agents/tools/ (not tools-mcp tools) are excluded
  refute_output --partial "| graphify"
  refute_output --partial "start-graphify-mcp"

  assert_well_formed_table 3
}

@test "devbot list accepts -a and --all" {
  run bash "$PROJECT_ROOT/bin/devbot" list commands -a
  [ "$status" -eq 0 ]
  assert_output --partial "| Command"

  run bash "$PROJECT_ROOT/bin/devbot" list commands --all
  [ "$status" -eq 0 ]
  assert_output --partial "| Command"
}

@test "devbot list --help prints usage" {
  run bash "$PROJECT_ROOT/bin/devbot" list --help
  [ "$status" -eq 0 ]
  assert_output --partial "Usage: devbot list"
  assert_output --partial "--all"
}

@test "devbot list rejects unknown flags and unknown types" {
  run bash "$PROJECT_ROOT/bin/devbot" list commands --bogus
  [ "$status" -ne 0 ]
  assert_output --partial "Unknown argument"

  run bash "$PROJECT_ROOT/bin/devbot" list bogus-type
  [ "$status" -ne 0 ]
  assert_output --partial "Unknown type"
}

@test "devbot list excludes disabled modules by default and includes them with --all" {
  # Temporarily disable a real MCP-shipping module to verify the filter. The
  # config is backed up in setup() and restored in teardown().
  cat > "${GLOBAL_CONFIG}" <<'JSONC'
{
  "modules": {"websearch": false}
}
JSONC

  run bash "$PROJECT_ROOT/bin/devbot" list mcps
  [ "$status" -eq 0 ]
  refute_output --partial "| websearch"

  run bash "$PROJECT_ROOT/bin/devbot" list mcps --all
  [ "$status" -eq 0 ]
  assert_output --partial "| websearch"
}

# ── audit-24 NOTE-3: harness/dynamic MCP servers appear in list mcps ─────────

@test "devbot list mcps includes dynamic harness servers tagged (harness)" {
  # A sandbox project whose .opencode/ holds a dynamic MCP manifest (e.g. the
  # jetbrains server, written by src/agentic/jetbrains/init.sh). These are
  # harness-level, not module mcp.json manifests, and must be listed.
  local sandbox
  sandbox="$(mktemp -d)"
  mkdir -p "${sandbox}/.opencode"
  cat > "${sandbox}/.opencode/jetbrains.mcp.json" <<'JSON'
{"jetbrains": {"type": "remote", "url": "http://localhost:64442"}}
JSON

  run bash -c "cd '${sandbox}' && bash '${PROJECT_ROOT}/bin/devbot' list mcps"
  rm -r "${sandbox}"

  [ "$status" -eq 0 ]
  assert_output --partial "(harness)"
  assert_output --partial "jetbrains"
}

# ── audit-24 NOTE-7: module_of fallback for non-agentic tool paths ───────────

@test "devbot list tools shows a real module name for src/tools tools" {
  # `list tools` enumerates the .agents/tools farm, which a linked worktree has
  # no copy of; CI seeds it with `devbot init`.
  [[ -d "${PROJECT_ROOT}/.agents/tools" ]] \
    || skip ".agents/tools farm is missing: run 'devbot init' to seed it"
  # list-projects lives in src/tools/devbot-cli/tools/ — outside src/agentic/. Its
  # module column must not be the raw relpath escape ("..").
  run bash "$PROJECT_ROOT/bin/devbot" list tools
  [ "$status" -eq 0 ]

  refute_output --partial "| .. |"
  # the devbot-cli module name should appear for list-projects
  assert_output --partial "| devbot-cli"
}
