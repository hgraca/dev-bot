#!/usr/bin/env bats
# =============================================================================
# src/harnesses/opencode-v2/tests/init_plugins_tests.bats
# plugin packages: linking, keeping and retiring.
#
# A dev-bot shim is recognised by its marker, a user's package is never claimed,
# and reset removes only what dev-bot owns.
#
# Split from init_tests.bats: bats parallelises across files only, and that file
# backed the suite's wall clock. Scenarios and seeds come from init_test_helper.
# =============================================================================

load "${BATS_TEST_DIRNAME}/../../../_shared/tests/lib/scenario"
load 'init_test_helper'

@test "reset removes dev-bot symlinks and keeps user files" {
  scenario_copy default
  # .opencode/agents is a delegated symlink, so plant the link in the
  # plugin dir — a real directory that reset walks.
  mkdir -p "${PROJECT}/.opencode/plugins"
  ln -sfn "${DEV_BOT_ROOT}/src/agentic/guards" "${PROJECT}/.opencode/plugins/guards"
  echo user > "${PROJECT}/.opencode/plugins/mine.ts"

  bash "${MODULE_DIR}/reset.sh" "${PROJECT}" >/dev/null

  refute [ -e "${PROJECT}/.opencode/plugins/guards" ]
  assert [ -f "${PROJECT}/.opencode/plugins/mine.ts" ]
}

@test "reset leaves the tree untouched when opencode-v2 is not selected" {
  printf '{ "harness": "opencode" }\n' > "${PROJECT}/.devbot.project.jsonc"
  mkdir -p "${PROJECT}/.opencode/agents"
  ln -sfn "${DEV_BOT_ROOT}/src/agentic/guards" "${PROJECT}/.opencode/agents/guards"

  run bash "${MODULE_DIR}/reset.sh" "${PROJECT}"
  assert_success
  assert [ -L "${PROJECT}/.opencode/agents/guards" ]
}

@test "reset keeps a user's broken symlink" {
  scenario_copy default
  mkdir -p "${PROJECT}/.opencode/plugins"
  ln -sfn "/nonexistent/user-target" "${PROJECT}/.opencode/plugins/mine"

  bash "${MODULE_DIR}/reset.sh" "${PROJECT}" >/dev/null

  assert [ -L "${PROJECT}/.opencode/plugins/mine" ]
}

@test "init keeps a user's own plugin entry file" {
  scenario user-plugin-entry

  run cat "${PROJECT}/.opencode/plugins/tui-defaults/index.ts"
  assert_output "export default {}"
}

@test "a v1-only plugin does not suppress the module's MCP under v2" {
  # opencodebase-index ships plugin.opencode.json only; that plugin does not load
  # under 2.x, so its canonical MCP must be registered instead.
  local cfg
  cfg="$(mktemp)"
  printf '{"codebase_index_provider": "opencodebase-index"}\n' > "${cfg}"

  DEV_BOT_GLOBAL_CONFIG="${cfg}" bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null

  run v2 get "${CONFIG}" mcp
  assert_success
  assert_output --partial '"opencodebase-index"'
  rm -f "${cfg}"
}

@test "init links no RETIRED TUI part" {
  # tui-defaults is still on the pre-2.3 API (its kv surface has no 2.3
  # equivalent), and provider-ttft was retired once 2.3's built-in prompt footer
  # started reporting ttft. Neither may come back.
  scenario default

  [ ! -e "${PROJECT}/.opencode/plugins/tui-defaults" ]
  [ ! -e "${PROJECT}/.opencode/plugins/provider-ttft" ]
  run v2 get "${CONFIG}" plugins
  refute_output --partial "tui-defaults"
  refute_output --partial "provider-ttft"
}

@test "init links the herdr pane-title package with its ./tui export" {
  # A TUI part rides on a plugin package: v2 resolves it through the package's
  # `exports`, and a package without the entry silently has no TUI half.
  scenario default

  local pkg="${PROJECT}/.opencode/plugins/herdr-pane-title"
  [ -f "${pkg}/index.ts" ] || fail "no server part at ${pkg}"
  [ -f "${pkg}/tui.ts" ] || fail "no TUI part at ${pkg}"

  run python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["exports"].get("./tui",""))' \
    "${pkg}/package.json"
  assert_success
  assert_output "./tui.ts"
}

@test "init links the agent-communication herdr adapter as a server plugin" {
  # The module's idle hook is a V1 plugin factory, which a v2 host skips; the
  # adapter package is what makes the pass run there at all.
  scenario default

  local pkg="${PROJECT}/.opencode/plugins/agent-communication-idle"
  [ -f "${pkg}/index.ts" ] || fail "no server part at ${pkg}"
  grep -q "agent-communication-idle/index.ts" "${pkg}/index.ts" || fail "index.ts does not re-export the adapter"
}

@test "init links the agent-communication wait nudge as a server plugin" {
  # Harness-owned and absent from the module's hooks.json, so nothing but this
  # test proves the package survives _retire_stale_plugin_dirs.
  scenario default

  local pkg="${PROJECT}/.opencode/plugins/agent-communication-wait-nudge"
  [ -f "${pkg}/index.ts" ] || fail "no server part at ${pkg}"
  grep -q "agent-communication-wait-nudge/index.ts" "${pkg}/index.ts" ||
    fail "index.ts does not re-export the plugin"
}

@test "every hook package is declared, so no package is retired on the next init" {
  # The declaration list is hand-maintained: a new package, directory or bare
  # .ts file, that omits it is linked and then deleted, which no other test can
  # see.
  local declared
  declared="$(python3 "${DEV_BOT_ROOT}/src/_shared/read_jsonc.py" \
    "${MODULE_DIR}/required-plugins.jsonc" server)"

  local path name
  for path in "${MODULE_DIR}"/hooks/*; do
    if [ -d "${path}" ]; then
      [ -f "${path}/index.ts" ] || continue
      name="$(basename "${path}")"
    elif [[ "${path}" == *.ts && "${path}" != *.test.ts ]]; then
      name="$(basename "${path%.ts}")"
    else
      continue
    fi
    [[ "${declared}" == *".opencode/plugins/${name}"* ]] ||
      fail "${name} is not declared in required-plugins.jsonc"
  done
}

@test "init retires the TTFT package an earlier build shipped" {
  scenario_copy default
  mkdir -p "${PROJECT}/.opencode/plugins/provider-ttft"
  printf '%s\n' "// dev-bot: generated opencode-v2 plugin shim (do not edit)" \
    "export { default } from \"/nope\"" >"${PROJECT}/.opencode/plugins/provider-ttft/index.ts"

  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null

  [ ! -e "${PROJECT}/.opencode/plugins/provider-ttft" ]
  run v2 get "${CONFIG}" plugins
  refute_output --partial "provider-ttft"
}

@test "init retires a plugin package this build no longer ships" {
  # An earlier init generated it (marker present) and listed it in the config.
  scenario_copy default
  mkdir -p "${PROJECT}/.opencode/plugins/old-plugin"
  printf '%s\n' "// dev-bot: generated opencode-v2 plugin shim (do not edit)" \
    "export { default } from \"/nope\"" >"${PROJECT}/.opencode/plugins/old-plugin/index.ts"
  v2 upsert-plugin "${CONFIG}" ".opencode/plugins/old-plugin" >/dev/null

  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null

  [ ! -e "${PROJECT}/.opencode/plugins/old-plugin" ]
  run v2 get "${CONFIG}" plugins
  refute_output --partial "old-plugin"
}

@test "init keeps a user's own plugin package" {
  scenario_copy default
  mkdir -p "${PROJECT}/.opencode/plugins/mine"
  printf 'export default { id: "mine", setup() {} }\n' \
    >"${PROJECT}/.opencode/plugins/mine/index.ts"

  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null

  assert [ -f "${PROJECT}/.opencode/plugins/mine/index.ts" ]
}

@test "init removes the v1 harness's plugin links" {
  scenario_copy default
  ln -sfn "${DEV_BOT_ROOT}/src/harnesses/opencode/hooks/on-hooks.ts" \
    "${PROJECT}/.opencode/plugins/on-hooks.ts"
  printf 'export default {}\n' >"${PROJECT}/.opencode/plugins/mine.ts"

  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null

  assert [ ! -e "${PROJECT}/.opencode/plugins/on-hooks.ts" ]
  assert [ -f "${PROJECT}/.opencode/plugins/mine.ts" ]
}

@test "init never removes through a symlinked plugin directory" {
  scenario_copy default
  local outside
  outside="$(mktemp -d)"
  printf '%s\n' "// dev-bot: generated opencode-v2 plugin shim (do not edit)" \
    >"${outside}/index.ts"
  ln -sfn "${outside}" "${PROJECT}/.opencode/plugins/elsewhere"

  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null

  assert [ -f "${outside}/index.ts" ]
  rm -r -f "${outside}"
}

@test "init never treats a symlinked entry file as a generated package" {
  scenario_copy default
  local outside
  outside="$(mktemp)"
  printf '%s\n' "// dev-bot: generated opencode-v2 plugin shim (do not edit)" >"${outside}"
  mkdir -p "${PROJECT}/.opencode/plugins/mine"
  ln -sfn "${outside}" "${PROJECT}/.opencode/plugins/mine/index.ts"

  bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null

  assert [ -d "${PROJECT}/.opencode/plugins/mine" ]
  assert [ -f "${outside}" ]
  rm -f "${outside}"
}

@test "init records every MCP key it registers" {
  scenario_copy default

  # Set equality, not a sample: a key registered without a record is a key no
  # later reset can retire, and it would stay live with its module disabled.
  run python3 - "${CONFIG}" "${PROJECT}/.opencode/.devbot-managed-mcps" <<'PY'
import sys
sys.path.insert(0, __import__("os").environ["V2_SHARED_DIR"])
from read_jsonc import load_jsonc

servers = sorted(load_jsonc(sys.argv[1]).get("mcp", {}).get("servers", {}))
recorded = sorted(
    line.split(":", 1)[1]
    for line in open(sys.argv[2]).read().splitlines()
    if line.startswith("mcp:")
)
assert servers == recorded, (servers, recorded)
print("RECORDED-ALL:OK")
PY
  assert_success
  grep -qF 'RECORDED-ALL:OK' <<< "$output" || fail "not every registered key is recorded"
}

@test "reset prunes a disabled module's servers whose keys differ from its name" {
  scenario_copy default

  # The k8s module's manifests are `k8s-<cluster>.mcp.json` (the filename keeps
  # the module's name, which is how a disabled module's manifests are found)
  # while the server keys inside them are `kctl-<key>`. Disabling the module
  # must take both, or a live server outlives the access it points at.
  printf '{ "harness": "opencode-v2", "modules": { "k8s": false } }\n' \
    > "${PROJECT}/.devbot.project.jsonc"
  printf '%s\n' '{"kctl-demo": {"type": "local", "command": ["bash", "-c", "true"]}}' \
    > "${PROJECT}/.opencode/k8s-demo.mcp.json"
  v2 merge-mcp "${CONFIG}" kctl-demo '{"type":"local","command":["bash","-c","true"]}'
  record_owned mcp kctl-demo
  # An unrelated server is not swept.
  v2 merge-mcp "${CONFIG}" other '{"type":"local","command":["bash","-c","true"]}'

  bash "${MODULE_DIR}/reset.sh" "${PROJECT}" >/dev/null

  refute [ -e "${PROJECT}/.opencode/k8s-demo.mcp.json" ]
  run v2 get "${CONFIG}" mcp.servers
  assert_success
  refute_output --partial '"kctl-demo"'
  assert_output --partial '"other"'
}

@test "reset of a disabled module's prefixed servers is byte-idempotent" {
  scenario_copy default

  printf '{ "harness": "opencode-v2", "modules": { "k8s": false } }\n' \
    > "${PROJECT}/.devbot.project.jsonc"
  printf '%s\n' '{"kctl-demo": {"type": "local", "command": ["bash", "-c", "true"]}}' \
    > "${PROJECT}/.opencode/k8s-demo.mcp.json"
  v2 merge-mcp "${CONFIG}" kctl-demo '{"type":"local","command":["bash","-c","true"]}'
  record_owned mcp kctl-demo

  bash "${MODULE_DIR}/reset.sh" "${PROJECT}" >/dev/null
  local after_first
  after_first="$(cat "${CONFIG}")"

  bash "${MODULE_DIR}/reset.sh" "${PROJECT}" >/dev/null

  assert_equal "$(cat "${CONFIG}")" "${after_first}"
}

@test "reset prunes a kctl key whose manifest is already gone" {
  scenario_copy default

  # A removed manifest leaves the merged key behind. It is not named after the
  # module, so only the prefix declared in mcp.dynamic.json finds it.
  printf '{ "harness": "opencode-v2", "modules": { "k8s": false } }\n' \
    > "${PROJECT}/.devbot.project.jsonc"
  v2 merge-mcp "${CONFIG}" kctl-demo '{"type":"local","command":["bash","-c","true"]}'
  record_owned mcp kctl-demo
  v2 merge-mcp "${CONFIG}" other '{"type":"local","command":["bash","-c","true"]}'

  bash "${MODULE_DIR}/reset.sh" "${PROJECT}" >/dev/null

  run v2 get "${CONFIG}" mcp.servers
  assert_success
  refute_output --partial '"kctl-demo"'
  assert_output --partial '"other"'
}

@test "reset leaves an MCP server the project registered under a module's name" {
  scenario_copy default

  # The reported bug: a project's own server under a module's name was deleted
  # on every reinit, as a success line. Nothing in the record names it, so it is
  # the project's and stays.
  printf '{ "harness": "opencode-v2", "modules": { "mdctx": false } }\n' \
    > "${PROJECT}/.devbot.project.jsonc"
  # The scenario's init registered one; the project's own entry is the one it
  # adds by hand, which the record cannot name.
  grep -vxF 'mcp:mdctx' "${PROJECT}/.opencode/.devbot-managed-mcps" \
    > "${PROJECT}/.opencode/.devbot-managed-mcps.tmp"
  mv "${PROJECT}/.opencode/.devbot-managed-mcps.tmp" "${PROJECT}/.opencode/.devbot-managed-mcps"
  v2 merge-mcp "${CONFIG}" mdctx '{"type":"local","command":["bash","-c","true"]}'

  run bash "${MODULE_DIR}/reset.sh" "${PROJECT}"
  assert_success
  assert_output --partial "left MCP 'mdctx'"
  assert_output --partial "dev-bot did not register it"

  run v2 get "${CONFIG}" mcp.servers
  assert_success
  assert_output --partial '"mdctx"'
}

@test "reset keeps an unrecorded entry left by a pre-record install" {
  scenario_copy default

  # Bootstrap: an install that predates the record cannot tell dev-bot's entries
  # from the project's, and guessing would delete the project's own server on
  # the first reinit. Unknown stays unknown; the entry survives as safe residue.
  printf '{ "harness": "opencode-v2", "modules": { "mdctx": false } }\n' \
    > "${PROJECT}/.devbot.project.jsonc"
  v2 merge-mcp "${CONFIG}" mdctx '{"type":"local","command":["bash","-c","true"]}'
  rm -f "${PROJECT}/.opencode/.devbot-managed-mcps"

  run bash "${MODULE_DIR}/reset.sh" "${PROJECT}"
  assert_success
  assert_output --partial "left MCP 'mdctx'"

  run v2 get "${CONFIG}" mcp.servers
  assert_output --partial '"mdctx"'
}

@test "reset prunes a recorded key after the module's declaration changed" {
  scenario_copy default

  # Ownership is recorded, never re-derived: byte equality with the module's
  # current URL would orphan dev-bot's own entry on a release that changes it,
  # leaving it registered with its module disabled.
  printf '{ "harness": "opencode-v2", "modules": { "mdctx": false } }\n' \
    > "${PROJECT}/.devbot.project.jsonc"
  v2 merge-mcp "${CONFIG}" mdctx '{"type":"remote","url":"https://an-older-release.example.test/mcp"}'
  record_owned mcp mdctx

  run bash "${MODULE_DIR}/reset.sh" "${PROJECT}"
  assert_success

  run v2 get "${CONFIG}" mcp.servers
  assert_success
  refute_output --partial '"mdctx"'
  # The record goes with the entry, so a later project entry under that name is
  # not claimed by a stale line.
  refute grep -qxF 'mcp:mdctx' "${PROJECT}/.opencode/.devbot-managed-mcps"
}

@test "init records the dynamic MCP keys it registers" {
  scenario_copy dynamic-mcp

  # A key registered without a record is one no later reset can retire.
  grep -qxF 'mcp:probe-tool' "${PROJECT}/.opencode/.devbot-managed-mcps"
  run v2 get "${CONFIG}" mcp.servers.probe-tool
  assert_success
  assert_output --partial '"type": "local"'
}

@test "reset drops a record whose entry the config no longer holds" {
  scenario_copy default

  # init recorded `mdctx`, then the entry went away behind dev-bot's back. A line
  # that outlives its entry would claim a project server added later under that
  # name, so the reset settles it instead of carrying it forward. Pin the mdctx
  # engine for this run — md-search is the default, and has no MCP server.
  DEVBOT_MEMORY_SEARCH_PROVIDER=mdctx bash "${MODULE_DIR}/init.sh" "${PROJECT}" >/dev/null
  printf '{ "harness": "opencode-v2", "modules": { "mdctx": false } }\n' \
    > "${PROJECT}/.devbot.project.jsonc"
  v2 remove-mcp "${CONFIG}" mdctx >/dev/null

  run bash "${MODULE_DIR}/reset.sh" "${PROJECT}"
  assert_success
  refute_output --partial "mdctx"

  refute grep -qxF 'mcp:mdctx' "${PROJECT}/.opencode/.devbot-managed-mcps"
  # A still-registered key keeps its line.
  grep -qxF 'mcp:context7' "${PROJECT}/.opencode/.devbot-managed-mcps"
}
