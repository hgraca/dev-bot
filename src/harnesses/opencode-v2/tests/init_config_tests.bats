#!/usr/bin/env bats
# =============================================================================
# src/harnesses/opencode-v2/tests/init_config_tests.bats
# the v2 config it seeds, and the v1 config it migrates.
#
# Auto-loaded plugin entries, MCP cwd pinning, the retired TUI list, the pre-v2
# backup, and the package.json / bun-pty ownership rules.
#
# Split from init_tests.bats: bats parallelises across files only, and that file
# backed the suite's wall clock. Scenarios and seeds come from init_test_helper.
# =============================================================================

load "${BATS_TEST_DIRNAME}/../../../_shared/tests/lib/scenario"
load 'init_test_helper'

@test "init seeds the v2 config shapes" {
  scenario default
  assert [ -f "${CONFIG}" ]
  run v2 has-legacy "${CONFIG}"
  assert_failure
  run v2 get "${CONFIG}" permissions
  assert_output --partial '"action": "external_directory"'
}

@test "init seeds a model pin for opencode's own subagents" {
  # Unpinned they inherit the root model, which is a free tier — @explore and
  # @general then fail on its quota and the task tool advertises agents that
  # cannot run (audit-02 F1).
  scenario default
  run v2 get "${CONFIG}" agents.explore.model
  assert_output --partial 'deepseek/deepseek-flash#high'
  run v2 get "${CONFIG}" agents.general.model
  assert_output --partial 'deepseek/deepseek-flash#high'
}

@test "reinit pins an agent the config never declared, and keeps a project's own" {
  cat >"${CONFIG}" <<'EOF'
{
  "model": "opencode/nemotron-3.5-lightning-free",
  "agents": { "devbot": { "model": "mine/devbot#high" }, "explore": {} }
}
EOF
  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success

  run v2 get "${CONFIG}" agents.general.model
  assert_output --partial 'deepseek/deepseek-flash#high'
  run v2 get "${CONFIG}" agents.devbot.model
  assert_output --partial 'mine/devbot#high'
  # Declared is declared: an entry with no model keeps inheriting the root.
  run v2 get "${CONFIG}" agents.explore
  assert_output '{}'
  run v2 get "${CONFIG}" agents.explore.model
  assert_failure

  local first
  first="$(md5sum "${CONFIG}" | cut -d' ' -f1)"
  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null
  assert_equal "$(md5sum "${CONFIG}" | cut -d' ' -f1)" "${first}"
}

@test "reinit creates the agents block a config never had" {
  # An older seed can predate the block entirely; without creating it the pins
  # cannot land, and @explore/@general stay on the exhausted root model.
  cat >"${CONFIG}" <<'EOF'
{
  "model": "opencode/nemotron-3.5-lightning-free"
}
EOF
  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success
  refute_output --partial "could not pin"

  run v2 get "${CONFIG}" agents.explore.model
  assert_output --partial 'deepseek/deepseek-flash#high'
  run v2 get "${CONFIG}" agents.general.model
  assert_output --partial 'deepseek/deepseek-flash#high'
  run v2 get "${CONFIG}" model
  assert_output --partial 'nemotron-3.5-lightning-free'

  local first
  first="$(md5sum "${CONFIG}" | cut -d' ' -f1)"
  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null
  assert_equal "$(md5sum "${CONFIG}" | cut -d' ' -f1)" "${first}"
}

@test "init is byte-idempotent across repeated runs" {
  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null
  local first
  first="$(md5sum "${CONFIG}" | cut -d' ' -f1)"
  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null
  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null
  assert_equal "$(md5sum "${CONFIG}" | cut -d' ' -f1)" "${first}"
}

@test "init links each plugin as a directory package" {
  scenario default
  local name entry
  for name in on-hooks mcp-sync skill-name-resolver; do
    assert [ -d "${PROJECT}/.opencode/plugins/${name}" ]
    entry="${PROJECT}/.opencode/plugins/${name}/index.ts"
    # MUST be a real file: v2 skips a symlinked plugin entry silently.
    assert [ -f "${entry}" ]
    refute [ -L "${entry}" ]
    grep -q "dev-bot: generated opencode-v2 plugin shim" "${entry}"
    grep -q 'export { default } from ' "${entry}"
  done
}

@test "init leaves auto-loaded plugins out of the config" {
  # v2 auto-loads every directory under .opencode/plugins/. A config entry for
  # one registers the plugin twice and the host fails the second copy with
  # "Duplicate plugin ID", which the TUI reports as a failed plugin.
  scenario default
  run v2 get "${CONFIG}" plugins
  assert_success
  refute_output --partial 'plugins/on-hooks'
  refute_output --partial 'plugins/mcp-sync'
  refute_output --partial 'plugins/skill-name-resolver'
}

@test "init drops config entries for auto-loaded plugins" {
  # A config seeded before the rule changed carries them; init must converge.
  scenario_copy default
  v2 upsert-plugin "${CONFIG}" ".opencode/plugins/on-hooks" >/dev/null
  v2 upsert-plugin "${CONFIG}" ".opencode/plugins/mine" >/dev/null
  v2 upsert-plugin "${CONFIG}" "opencode-some-package@1.2.3" >/dev/null

  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null

  run v2 get "${CONFIG}" plugins
  refute_output --partial '.opencode/plugins/'
  assert_output --partial 'opencode-some-package@1.2.3'
}


@test "init leaves root-level module assets alone" {
  # The sweep must only touch the harness-owned farms: .opencode/ root also
  # holds module MCP wrappers, and deleting those breaks them with exit 127.
  scenario root-asset

  assert [ -L "${PROJECT}/.opencode/tools-mcp-serve.sh" ]
}

@test "init retires the v1 v2/ plugin farm including its nested dir" {
  # A leftover `.opencode/v2/plugins/` (from an earlier layout) must not survive:
  # rmdir is non-recursive, so the parent only goes once the child is gone.
  scenario v2-farm _seed_v2_farm
  refute [ -d "${PROJECT}/.opencode/v2" ]
}

@test "a fresh init does not recreate the retired v2/ plugin farm" {
  # The template used to ship v2/plugins/.gitkeep: the dir COPY keeps it (only
  # bare .gitkeep entries are skipped), so the sweep's rmdir found the dir
  # non-empty and the later .gitkeep removal left an empty retired farm behind
  # on every reinit (audit-02 F1). A project that starts clean proves it.
  scenario default
  refute [ -d "${PROJECT}/.opencode/v2" ]
}

@test "every plugin directory carries a package.json" {
  scenario default
  local name
  for name in on-hooks mcp-sync skill-name-resolver; do
    assert [ -f "${PROJECT}/.opencode/plugins/${name}/package.json" ]
    python3 -c "
import json,sys
d=json.load(open('${PROJECT}/.opencode/plugins/${name}/package.json'))
assert d['name'].startswith('devbot-'), d
assert 'exports' in d, d
"
  done
}

@test "init retires the pty package an earlier build linked" {
  # The PTY extension is no longer shipped: required-plugins.jsonc dropped it, so
  # a stale shim package has to be removed or the host keeps auto-loading it.
  scenario pty-package

  refute [ -e "${PROJECT}/.opencode/plugins/pty" ]
}

@test "init drops a bun-pty dependency it recorded as its own" {
  # The retired PTY extension was its only consumer. The ownership record is what
  # keeps the edit from touching a dependency the project declared.
  mkdir -p "${PROJECT}/.opencode"
  printf '{ "dependencies": { "bun-pty": "^0.4.10" } }\n' > "${PROJECT}/.opencode/package.json"
  printf 'bun-pty\n' > "${PROJECT}/.opencode/.devbot-managed-deps"

  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success
  assert_output --partial "Dropped bun-pty"

  run python3 -c "import json; print(json.load(open('${PROJECT}/.opencode/package.json')).get('dependencies', {}))"
  refute_output --partial "bun-pty"
  [ ! -e "${PROJECT}/.opencode/.devbot-managed-deps" ]
}

@test "a package.json the project already had is not claimed" {
  scenario existing-package

  [ ! -e "${PROJECT}/.opencode/.devbot-managed-deps" ]
  run python3 -c "import json; print(json.load(open('${PROJECT}/.opencode/package.json')).get('dependencies', {}))"
  assert_output --partial "bun-pty"
}

@test "init pins local MCP servers to the project directory" {
  scenario_copy default
  # A local server carried over from a migrated v1 config has no cwd, and v2
  # spawns it outside the project — its relative wrapper path then exits 127.
  v2 merge-mcp "${CONFIG}" demo '{"type":"local","command":["bash","x.sh"]}'

  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null

  run python3 "${MODULE_DIR}/lib/v2config.py" get "${CONFIG}" mcp.servers.demo.cwd
  assert_success
  assert_output --partial "${PROJECT}"
}

@test "init sweeps a dev-bot symlink and keeps user files" {
  scenario sweep

  refute [ -e "${PROJECT}/.opencode/plugins/gone.ts" ]
  assert [ -f "${PROJECT}/.opencode/plugins/mine.ts" ]
}

@test "init drops the emptied v1 plugin farms" {
  scenario tui-farms

  refute [ -d "${PROJECT}/.opencode/tui-plugins" ]
}

@test "init retires the v1 TUI plugin list and keeps the rest" {
  # opencode 2.3 still applies a project tui.json. Its v1 seed re-declared
  # opencode-tabs@0.3.0 (rejected by 2.3's TUI module validator) and three
  # ./tui-plugins/* paths this harness no longer links.
  scenario tui-json

  run python3 "${DEV_BOT_ROOT}/src/_shared/read_jsonc.py" "${PROJECT}/.opencode/tui.json" plugin
  refute_output --partial 'opencode-tabs'
  refute_output --partial 'tui-plugins'
  assert_output --partial 'opencode-mine@1.0.0'
  run python3 "${DEV_BOT_ROOT}/src/_shared/read_jsonc.py" "${PROJECT}/.opencode/tui.json" plugin_enabled
  assert_output --partial 'internal:sidebar-context'
}

@test "init migrates a v1 config and leaves a backup" {
  git -C "${PROJECT}" init -q
  cat > "${CONFIG}" <<'EOF'
{
  "model": "p/m",
  "plugin": ["a-plugin", ["./x.ts", {"k": 1}], ".opencode/plugins/on-hooks.ts", "opencode-pty@0.3.6"],
  "permission": {"bash": {"*": "allow", "sudo *": "ask"}, "edit": "allow", "list": "allow"},
  "agent": {"devbot": {"model": "p/m", "variant": "high"}, "plan": {"disable": true}},
  "provider": {"p": {"npm": "@x/y", "options": {"t": 1}}},
  "mcp": {"s": {"type": "local", "command": ["c"], "enabled": false}},
  "lsp": true
}
EOF
  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success

  assert [ -f "${CONFIG}.pre-v2.bak" ]
  # The backup must not linger as an untracked file in the consumer's repo.
  run git -C "${PROJECT}" check-ignore -v opencode.jsonc.pre-v2.bak
  assert_success
  assert_output --partial "opencode.jsonc.pre-v2.bak"
  run grep -c "DEVBOT - config backup" "${PROJECT}/.gitignore"
  assert_output "2"
  run v2 has-legacy "${CONFIG}"
  assert_failure

  run v2 get "${CONFIG}" permissions
  assert_output --partial '"action": "shell"'
  assert_output --partial '"resource": "sudo *"'
  refute_output --partial '"action": "list"'

  run v2 get "${CONFIG}" mcp.servers
  assert_output --partial '"disabled": true'
  refute_output --partial '"enabled"'

  run v2 get "${CONFIG}" agents
  assert_output --partial '"model": "p/m#high"'
  assert_output --partial '"disabled": true'

  run v2 get "${CONFIG}" providers
  assert_output --partial '"package": "@x/y"'
  assert_output --partial '"settings"'
}

# ── Modules this harness provides natively ───────────────────────────────────
# OpenCode 2.x ships its own websearch tool, so the devbot module would only add
# a duplicate MCP server (one tool, plus its schema and instruction block in
# every session). The exclusion is unconditional — the module's enabled flag
# cannot bring it back — and reinit says why, once.

@test "websearch: not registered when the module is enabled" {
  printf '{ "harness": "opencode-v2", "modules": { "websearch": true } }\n' > "${PROJECT}/.devbot.project.jsonc"

  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success
  assert_output --partial "built-in websearch tool"

  run v2 get "${CONFIG}" "mcp.servers.websearch"
  assert_output ""
}

@test "websearch: not registered when the module is disabled either" {
  # The ignore is unconditional, not a consequence of enablement: no config
  # flip may re-enable it on this harness.
  printf '{ "harness": "opencode-v2", "modules": { "websearch": false } }\n' > "${PROJECT}/.devbot.project.jsonc"

  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success
  assert_output --partial "built-in websearch tool"

  run v2 get "${CONFIG}" "mcp.servers.websearch"
  assert_output ""
}

@test "websearch: an entry an earlier init wrote is removed" {
  # merge-mcp is add-only, so an existing entry survives registration; the
  # exclusion has to retire it or the duplicate server stays live. The record is
  # what says the entry is dev-bot's — the same rule every other prune uses.
  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null
  local canonical_url
  canonical_url="$(python3 "${DEV_BOT_ROOT}/src/_shared/read_jsonc.py" \
    "${DEV_BOT_ROOT}/src/agentic/websearch/mcp.json" mcp websearch url)"
  v2 merge-mcp "${CONFIG}" websearch "{\"type\":\"remote\",\"url\":\"${canonical_url}\"}"
  record_owned mcp websearch

  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success
  assert_output --partial "removed the MCP entry this harness provides natively"

  run v2 get "${CONFIG}" "mcp.servers.websearch"
  assert_output ""
}

@test "websearch: an entry the record names is removed after the module URL changes" {
  # Ownership inferred from the module's current declaration would stop matching
  # the moment a release changes that URL: the stale entry would stay registered
  # and the notice would blame the project for dev-bot's own entry.
  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null
  v2 merge-mcp "${CONFIG}" websearch '{"type":"remote","url":"https://an-older-release.example.test/mcp"}'
  record_owned mcp websearch

  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success
  assert_output --partial "removed the MCP entry this harness provides natively"

  run v2 get "${CONFIG}" "mcp.servers.websearch"
  assert_output ""
}

@test "websearch: a server the project configured itself survives" {
  # A project may run its own MCP service under that name. The record decides,
  # not the name and not the URL: deleting the project's server on every reinit
  # would be worse than the duplicate this exclusion removes.
  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null
  v2 merge-mcp "${CONFIG}" websearch '{"type":"remote","url":"https://search.example.test/mcp"}'

  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success
  assert_output --partial "left MCP 'websearch'"
  assert_output --partial "dev-bot did not register it"

  run v2 get "${CONFIG}" "mcp.servers.websearch.url"
  assert_output --partial "search.example.test"
}

@test "websearch: the notice is printed once per run" {
  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success
  [ "$(printf '%s\n' "${output}" | grep -c 'built-in websearch tool')" -eq 1 ]
}

@test "websearch: the exclusion is a list, not a blanket MCP skip" {
  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success
  # A module this harness does not provide natively is still registered.
  run v2 get "${CONFIG}" "mcp.servers"
  assert_output --partial "devbot-tools"
  refute_output --partial "websearch"
}

# ── the install root is established, not inherited ───────────────────────────
# init.sh sources _shared through $DEV_BOT_ROOT; reading it before defaulting
# meant only a shell that happens to export it survived `set -u`.

@test "init runs without DEV_BOT_ROOT in the environment" {
  # Uses the test's own empty project rather than a scenario: the subject is the
  # environment init starts in, so it must be the only thing being varied.
  run env -u DEV_BOT_ROOT bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success
  assert [ -f "${CONFIG}" ]
}

@test "init says the harness must restart after retiring a stale package" {
  # `_retire_stale_plugin_dirs` drops a package no longer declared, and the host
  # keeps the registration it made at startup until it reloads its plugins.
  local dir="${PROJECT}/.opencode/plugins/legacy"
  mkdir -p "${dir}"
  printf '%s\n' "// dev-bot: generated opencode-v2 plugin shim (do not edit)" >"${dir}/index.ts"
  printf '{"name":"devbot-legacy","version":"0.0.0","type":"module","exports":{".":"./index.ts"}}\n' >"${dir}/package.json"

  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"

  assert_success
  refute [ -e "${dir}" ]
  assert_output --partial "restart the harness"
}

@test "init says the harness must restart after retiring a v1 plugin link" {
  local target="${DEV_BOT_ROOT}/src/harnesses/opencode-v2/hooks/mcp-sync.ts"
  [ -f "${target}" ] || skip "fixture hook missing: ${target}"
  mkdir -p "${PROJECT}/.opencode/plugins"
  ln -s "${target}" "${PROJECT}/.opencode/plugins/legacy.ts"

  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"

  assert_success
  refute [ -e "${PROJECT}/.opencode/plugins/legacy.ts" ]
  assert_output --partial "restart the harness"
}

@test "a failed MCP registration is fatal, not a warning" {
  # This used to provoke the failure with an unparseable config. The up-front
  # gate now refuses that before any registration is attempted, so the contract
  # is asserted at its source: whatever sets the flag must end the run.
  run grep -A2 'MCP_REGISTRATION_FAILED:-0' "${MODULE_DIR}/init.sh"

  assert_success
  assert_output --partial "exit 1"
}

@test "init refuses a project whose opencode.jsonc does not parse" {
  # A single bad byte here used to surface as a dozen unrelated WARN lines (MCP
  # registration, the external_directory grants, every dynamic manifest) and a
  # half-wired project. start.sh already refuses to boot on it; the repair path
  # must refuse as early, and before it mutates anything.
  printf '{ "snapshots": false,\n  "experimental": { "todo": true }\n  "instructions": [] }\n' \
    >"${CONFIG}"

  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"

  assert_failure
  assert_output --partial "is not valid JSONC"
  assert_output --partial "line 3"
  refute [ -e "${PROJECT}/.opencode/skills" ]
}

@test "a failed external_directory reconcile names the reason, not just the file" {
  # Naming only the config made this read as a second, independent problem with
  # the same file — the reason is what tells the reader otherwise.
  printf '{ "permissions": "not-an-array" }\n' >"${CONFIG}"

  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"

  assert_output --partial "external_directory: could not reconcile"
  assert_output --partial "top-level"
}

@test "a failed MCP registration stops the run before the cosmetic tail" {
  # A parseable config that cannot take servers: the run must end here, not go
  # on to tidy .gitkeep files and pick a default agent for a broken project.
  printf '{ "mcp": "not-an-object" }\n' >"${CONFIG}"

  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"

  assert_failure
  assert_output --partial "some MCP servers could not be registered"
  refute_output --partial "default agent is"
}

# ── a module whose canonical manifest changed SHAPE ───────────────────────────
# Registration is insert-only, so without a refresh a stale entry survives every
# reinit. That is how the pre-gateway playwright launcher outlived the wrapper it
# spawns: each session logged `MCP server process exited with code 1` and no
# amount of reinitialising repaired it.
_seed_playwright_module() {
  cat >"${PROJECT}/.devbot.project.jsonc" <<'JSONC_EOF'
{ "harness": "opencode-v2", "modules": { "playwright": true } }
JSONC_EOF
}

_seed_stale_playwright() {
  local switch=""
  [[ -n "${1:-}" ]] && switch=$',\n        "disabled": '"${1}"
  cat >"${CONFIG}" <<JSONC_EOF
{
  "mcp": {
    "servers": {
      "playwright": {
        "type": "local",
        "command": ["bash", "-c", "exec node .opencode/playwright-mcp-wrapper.js docker run --rm -i mcp/playwright"]${switch}
      }
    }
  }
}
JSONC_EOF
}

@test "init replaces a stale module MCP entry and keeps the user's switch" {
  _seed_playwright_module
  _seed_stale_playwright false
  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null
  run v2 get "${CONFIG}" mcp.servers.playwright
  assert_success
  assert_output --partial '"url": "http://127.0.0.1:18505/mcp"'
  # Removing the key instead of replacing it would hand playwright back to the
  # module default (`disabled: true`) and silently switch a working server off.
  assert_output --partial '"disabled": false'
  refute_output --partial 'playwright-mcp-wrapper'
}

@test "init gives a refreshed entry the module default when the config had no switch" {
  _seed_playwright_module
  _seed_stale_playwright
  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null
  run v2 get "${CONFIG}" mcp.servers.playwright
  assert_success
  assert_output --partial '"url": "http://127.0.0.1:18505/mcp"'
  assert_output --partial '"disabled": true'
}

@test "a second init does not refresh an entry that is already current" {
  # A churning refresh reorders the mcp map and rewrites the file on every
  # reinit; the fix has to converge after the first repair.
  _seed_playwright_module
  _seed_stale_playwright false
  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null
  local first
  first="$(md5sum "${CONFIG}" | cut -d' ' -f1)"
  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success
  refute_output --partial 'refreshed stale MCP'
  assert_equal "$(md5sum "${CONFIG}" | cut -d' ' -f1)" "${first}"
}

@test "the v2 refresh list matches the v1 list (a migrated config carries v1 entries)" {
  # A project that switches harness keeps its entries: migrate_v1.py copies them
  # into mcp.servers verbatim, and bin/init.sh registers no MCPs for this
  # harness. So every module the v1 list can refresh must be refreshable here,
  # or the move strands it (a pre-consolidation mdctx launcher survived every
  # v2 reinit before this list matched). Comparing the two lists keeps them one
  # decision without a shared constant; the v1 reset test asserts its contents.
  local v2_list v1_list
  v2_list="$(grep -E '^[[:space:]]*local refresh_modules=' "${MODULE_DIR}/init.sh" | sed -E 's/.*="(.*)"/\1/' || true)"
  v1_list="$(grep -E '^[[:space:]]*local refresh_modules=' "${DEV_BOT_ROOT}/bin/init.sh" | sed -E 's/.*="(.*)"/\1/' || true)"
  [[ -n "${v2_list}" && -n "${v1_list}" ]] || fail "could not read a refresh list (v2='${v2_list}' v1='${v1_list}')"
  assert_equal "$(tr ' ' '\n' <<<"${v1_list}" | grep -v '^$' | sort)" \
               "$(tr ' ' '\n' <<<"${v2_list}" | grep -v '^$' | sort)"
}

@test "refresh: a runtime-disabled listed module keeps its switch on v2" {
  # Every listed module now declares `enabled`, so a `disabled` the harness's own
  # toggle wrote (mcp-sync) is user intent and must survive the replacement: the
  # entry converges with the switch intact. `disabled: true` is the direction that
  # exercises the gate — set-mcp-disabled returns early when the wanted value
  # equals the absent-key default, so `false` never re-inserts the field.
  cat >"${PROJECT}/.devbot.project.jsonc" <<'JSONC_EOF'
{ "harness": "opencode-v2", "modules": { "mdctx": true } }
JSONC_EOF
  cat >"${CONFIG}" <<'JSONC_EOF'
{
  "mcp": {
    "servers": {
      "mdctx": { "type": "local", "command": ["bash", "-c", "old-launcher"], "disabled": true }
    }
  }
}
JSONC_EOF
  DEVBOT_MEMORY_SEARCH_PROVIDER=mdctx bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null
  run v2 get "${CONFIG}" mcp.servers.mdctx
  assert_success
  assert_output --partial '"url": "http://127.0.0.1:18501/mcp"'
  assert_output --partial '"disabled": true'

  run env DEVBOT_MEMORY_SEARCH_PROVIDER=mdctx bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success
  refute_output --partial 'refreshed stale MCP'
}

@test "websearch: a project entry at the module's own URL survives without a record" {
  # The strongest form of the rule: the old test compared URLs, so an entry that
  # matched the module's declaration was deleted even though the project wrote
  # it. Only the record decides now.
  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null
  local canonical_url
  canonical_url="$(python3 "${DEV_BOT_ROOT}/src/_shared/read_jsonc.py" \
    "${DEV_BOT_ROOT}/src/agentic/websearch/mcp.json" mcp websearch url)"
  v2 merge-mcp "${CONFIG}" websearch "{\"type\":\"remote\",\"url\":\"${canonical_url}\"}"

  run bash "${MODULE_DIR}/init.sh" "${PROJECT}"
  assert_success
  assert_output --partial "left MCP 'websearch'"
  assert_output --partial "dev-bot did not register it"

  run v2 get "${CONFIG}" "mcp.servers.websearch.url"
  assert_output --partial "mcp.exa.ai"
}
