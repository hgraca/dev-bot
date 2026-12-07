#!/usr/bin/env bats
# =============================================================================
# src/agentic/signoz/tests/signoz_tests.bats
# Tests for the signoz module (observability MCP server + agent skills).
#
# The MCP server runs inside the SigNoz stack and is reached over https, so the
# module is a declaration: no container, no per-machine binary, no per-harness
# symlink — only the agent skills are wired per project. The endpoint defaults
# to the stack's server and is overridable through `signoz.mcp_url` in the
# project (or global) config, which is what the {var:...} token and the `_vars`
# declaration in mcp.json are for.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../../.." && pwd)"
}

# ── MCP manifest ─────────────────────────────────────────────────────────────

@test "canonical mcp.json points at the stack endpoint through a declared var" {
  run python3 -c "
import json
d = json.load(open('${MODULE_DIR}/mcp.json'))
m = d['mcp']['signoz']
declared = d['_vars']['SIGNOZ_MCP_URL']
assert m['type'] == 'http', m
# The URL is a token, never a literal: the override has to reach it.
assert m['url'] == '{var:SIGNOZ_MCP_URL}', m
# The default is deployment configuration, not code: the global config carries
# it (seeded by the 1.28.0 migration and the shipped dist config).
assert declared['section'] == 'signoz', declared
assert declared['config'] == 'mcp_url', declared
assert 'default' not in declared, declared
assert 'command' not in m, m
assert 'env' not in m, m
# Wired but not started: opencode honors the flag, claudecode drops it.
assert m['enabled'] is False, m
print('MCP:OK')
"
  assert_success
  grep -qF 'MCP:OK' <<< "$output" || fail "canonical mcp.json shape wrong"
}

@test "mcp.json sends the key as SIGNOZ-API-KEY from the env token" {
  # The server's per-request auth mode: the header carries the service-account
  # key, kept as an {env:} token so no secret lands in a generated config.
  run python3 -c "
import json
m = json.load(open('${MODULE_DIR}/mcp.json'))['mcp']['signoz']
assert m['headers'] == {'SIGNOZ-API-KEY': '{env:SIGNOZ_AUTH_TOKEN}'}, m
print('HDR:OK')
"
  assert_success
  grep -qF 'HDR:OK' <<< "$output" || fail "signoz header wrong"
}

@test "the translator resolves the stack endpoint for both harnesses" {
  local translate="${PROJECT_ROOT}/src/_shared/mcp_translate.py"
  local sandbox
  sandbox="$(mktemp -d)"
  printf '{ "signoz": { "mcp_url": "https://mcp-signoz.get-e.com/mcp" } }\n' \
    > "${sandbox}/global.jsonc"

  run python3 "${translate}" "${MODULE_DIR}/mcp.json" opencode \
    --project "${sandbox}" --global-config "${sandbox}/global.jsonc"
  assert_success
  assert_output --partial '"url": "https://mcp-signoz.get-e.com/mcp"'
  assert_output --partial '"{env:SIGNOZ_AUTH_TOKEN}"'

  run python3 "${translate}" "${MODULE_DIR}/mcp.json" claudecode \
    --project "${sandbox}" --global-config "${sandbox}/global.jsonc"
  assert_success
  assert_output --partial '"url": "https://mcp-signoz.get-e.com/mcp"'
  # Claude Code's native spelling of the same indirection.
  assert_output --partial '"${SIGNOZ_AUTH_TOKEN}"'

    rm -rf "${sandbox}"
}

@test "a project config overrides the endpoint without touching the repo" {
  local translate="${PROJECT_ROOT}/src/_shared/mcp_translate.py"
  local sandbox
  sandbox="$(mktemp -d)"
  mkdir -p "${sandbox}/proj"
  printf '{ "signoz": { "mcp_url": "https://signoz-mcp.internal.example/mcp" } }\n' \
    > "${sandbox}/proj/.devbot.project.jsonc"

  run python3 "${translate}" "${MODULE_DIR}/mcp.json" opencode \
    --project "${sandbox}/proj" --global-config /dev/null
  assert_success
  assert_output --partial '"url": "https://signoz-mcp.internal.example/mcp"'
  refute_output --partial 'mcp-signoz.get-e.com'

    rm -rf "${sandbox}"
}

@test "the staleness oracle accepts an overridden endpoint and rejects a foreign one" {
  # Without this, an overridden URL reads stale on every reinit and the entry
  # is replaced forever: the oracle is what init consults before refreshing.
  local oracle="${PROJECT_ROOT}/src/_shared/mcp_key_is_current.py"
  local sandbox
  sandbox="$(mktemp -d)"
  mkdir -p "${sandbox}/proj"
  printf '{ "signoz": { "mcp_url": "https://override.example/mcp" } }\n' \
    > "${sandbox}/proj/.devbot.project.jsonc"

  printf '%s\n' '{"mcp":{"signoz":{"type":"remote","url":"https://override.example/mcp","oauth":false,"headers":{"SIGNOZ-API-KEY":"{env:SIGNOZ_AUTH_TOKEN}"},"enabled":false}}}' \
    > "${sandbox}/current.jsonc"
  printf '%s\n' '{"mcp":{"signoz":{"type":"remote","url":"https://somewhere.else/mcp","oauth":false,"headers":{"SIGNOZ-API-KEY":"{env:SIGNOZ_AUTH_TOKEN}"},"enabled":false}}}' \
    > "${sandbox}/stale.jsonc"

  run python3 "${oracle}" "${sandbox}/current.jsonc" "${MODULE_DIR}/mcp.json" signoz opencode \
    --project "${sandbox}/proj" --global-config /dev/null
  assert_success

  run python3 "${oracle}" "${sandbox}/stale.jsonc" "${MODULE_DIR}/mcp.json" signoz opencode \
    --project "${sandbox}/proj" --global-config /dev/null
  assert_failure

    rm -rf "${sandbox}"
}

@test "MCP integration is a single canonical mcp.json, not a plugin" {
  [ -f "${MODULE_DIR}/mcp.json" ]
  [ ! -f "${MODULE_DIR}/mcp.opencode.json" ]
  [ ! -f "${MODULE_DIR}/mcp.claudecode.json" ]
  [ ! -f "${MODULE_DIR}/plugin.opencode.json" ]
}

@test "the local gateway is gone: no compose file, no up.sh" {
  # The container that used to serve this module is retired; the endpoint lives
  # in the SigNoz stack. A re-added compose file would start a stray server.
  [ ! -f "${MODULE_DIR}/docker-compose.yml" ]
  [ ! -e "${MODULE_DIR}/up.sh" ]
}

@test "the module never touches docker" {
  # The server runs in the SigNoz stack, and the one container an older install
  # left behind is removed by `devbot down` as an orphan — under the up lock and
  # the session gate, which an install/update script cannot honour (a live
  # session may still be wired to that port). Nothing in this module calls
  # docker, so nothing here can race a start.
  # Comments may NAME docker (to explain why nothing calls it); a command line
  # may not.
  run bash -c "grep -rn 'docker' '${MODULE_DIR}' --include='*.sh' | grep -v ':[0-9]*: *#'"
  assert_failure
}

@test "README of the retirement lives where the next author looks" {
  # The module's functions.sh states why the container is not swept here, so a
  # future "cleanup" does not reintroduce the race.
  run grep -q 'remove-orphans' "${MODULE_DIR}/functions.sh"
  assert_success
  run grep -q 'session' "${MODULE_DIR}/functions.sh"
  assert_success
}

@test "pre.sh no longer requires docker" {
  run grep -c '_prereq_manual docker' "${MODULE_DIR}/pre.sh"
  assert_equal "$output" "0"
  run grep -q '_prereq_manual npx' "${MODULE_DIR}/pre.sh"
  assert_success
}

# ── No per-machine binary / per-harness symlink ──────────────────────────────

@test "install.sh no longer downloads a per-machine MCP binary" {
  run grep -c '_download_binary\|releases/latest/download' "${MODULE_DIR}/install.sh"
  assert_equal "$output" "0"
}

@test "init.sh no longer symlinks an MCP binary into harness dirs" {
  run grep -c 'signoz-mcp-server' "${MODULE_DIR}/init.sh"
  assert_equal "$output" "0"
}

@test "functions.sh drops the now-unused archive-name helper" {
  run grep -c '_signoz_archive_name' "${MODULE_DIR}/functions.sh"
  assert_equal "$output" "0"
}

# ── Lifecycle scripts ────────────────────────────────────────────────────────

@test "install/update/pre/init scripts exist and are executable" {
  for s in install.sh update.sh pre.sh init.sh; do
    [ -f "${MODULE_DIR}/$s" ]
    [ -x "${MODULE_DIR}/$s" ]
  done
}

@test "functions.sh sources the shared library" {
  run grep -q '_shared/functions.sh' "${MODULE_DIR}/functions.sh"
  assert_success
}

# ── Update: the retired per-machine binary must be gone from every script ─────

@test "no signoz script references the retired per-machine binary" {
  # Regression (review F1): the binary removal was swept through install.sh but
  # not update.sh, which kept calling the deleted _signoz_archive_name under
  # `set -e` and died with exit 127 on every `devbot update`.
  run grep -rn '_signoz_archive_name\|signoz-mcp-server' "${MODULE_DIR}" --include='*.sh'
  assert_failure
}

@test "update.sh executes cleanly with a sandboxed DEV_BOT_ROOT" {
  # Executes the script rather than grepping it: the file-shape assertions above
  # are exactly what let a script that exits 127 pass the suite.
  sandbox="$(mktemp -d)"
  mockbin="${sandbox}/mockbin"
  mkdir -p "${mockbin}" "${sandbox}/storage/signoz/skills"

  # Stub npx so the skills step succeeds without touching the network, laying
  # down the .agents/skills layout the real CLI produces.
  cat > "${mockbin}/npx" <<'MOCK'
#!/usr/bin/env bash
mkdir -p .agents/skills/signoz-skill
: > .agents/skills/signoz-skill/SKILL.md
exit 0
MOCK
  chmod +x "${mockbin}/npx"

  # Fail loudly if the retired download path is ever attempted.
  local tool
  for tool in curl wget tar; do
    cat > "${mockbin}/${tool}" <<MOCK
#!/usr/bin/env bash
echo "UNEXPECTED ${tool} invocation" >&2
exit 1
MOCK
    chmod +x "${mockbin}/${tool}"
  done

  run env DEV_BOT_ROOT="${sandbox}" PATH="${mockbin}:${PATH}" \
    bash "${MODULE_DIR}/update.sh"

  assert_success
  refute_output --partial "UNEXPECTED"
  refute_output --partial "command not found"
  # The skills actually landed in the sandboxed storage.
  [ -f "${sandbox}/storage/signoz/skills/signoz-skill/SKILL.md" ]

  rm -rf "${sandbox}"
}

# ── Retired per-machine binary cleanup ──────────────────────────────────────

@test "install.sh removes the retired per-machine binary from an older install" {
  # Review F12: install.sh stopped managing the binary, but an install that
  # predates the shared gateway keeps tens of MB under storage/signoz/bin.
  sandbox="$(mktemp -d)"
  mkdir -p "${sandbox}/storage/signoz/bin" "${sandbox}/storage/signoz/skills/a-skill"
  : > "${sandbox}/storage/signoz/bin/signoz-mcp-server"

  run env DEV_BOT_ROOT="${sandbox}" bash "${MODULE_DIR}/install.sh"

  assert_success
  assert_output --partial "Removed the retired per-machine MCP binary"
  [ ! -e "${sandbox}/storage/signoz/bin" ]
  # The skills survive the cleanup.
  [ -d "${sandbox}/storage/signoz/skills/a-skill" ]
  rm -rf "${sandbox}"
}

@test "install.sh is a no-op cleanup when the retired binary is already gone" {
  sandbox="$(mktemp -d)"
  mkdir -p "${sandbox}/storage/signoz/skills/a-skill"

  run env DEV_BOT_ROOT="${sandbox}" bash "${MODULE_DIR}/install.sh"

  assert_success
  refute_output --partial "Removed the retired"
  rm -rf "${sandbox}"
}

# ── Per-project init ────────────────────────────────────────────────────────

@test "init.sh fetches the skills when they are not installed yet" {
  sandbox="$(mktemp -d)"
  project="${sandbox}/project"
  mockbin="${sandbox}/mockbin"
  mkdir -p "${mockbin}" "${project}"
  echo '{}' > "${sandbox}/.devbot.global.jsonc"
  echo '{}' > "${project}/.devbot.project.jsonc"

  # The layout the real CLI writes in the temp CWD the helper `cd`s into.
  cat > "${mockbin}/npx" <<'MOCK'
#!/usr/bin/env bash
mkdir -p .agents/skills/signoz-generating-queries
: > .agents/skills/signoz-generating-queries/SKILL.md
exit 0
MOCK
  chmod +x "${mockbin}/npx"

  run env DEV_BOT_ROOT="${sandbox}" PATH="${mockbin}:${PATH}" \
    bash "${MODULE_DIR}/init.sh" "${project}"

  assert_success
  [ -f "${sandbox}/storage/signoz/skills/signoz-generating-queries/SKILL.md" ]
  rm -rf "${sandbox}"
}

@test "init.sh does not re-fetch the skills when they are already installed" {
  sandbox="$(mktemp -d)"
  project="${sandbox}/project"
  mockbin="${sandbox}/mockbin"
  mkdir -p "${mockbin}" "${sandbox}/storage/signoz/skills/signoz-generating-queries" "${project}"
  : > "${sandbox}/storage/signoz/skills/signoz-generating-queries/SKILL.md"
  echo '{}' > "${sandbox}/.devbot.global.jsonc"
  echo '{}' > "${project}/.devbot.project.jsonc"

  # Any npx call here would be a bug: the skills are already provisioned.
  cat > "${mockbin}/npx" <<'MOCK'
#!/usr/bin/env bash
echo "UNEXPECTED npx invocation" >&2
exit 1
MOCK
  chmod +x "${mockbin}/npx"

  run env DEV_BOT_ROOT="${sandbox}" PATH="${mockbin}:${PATH}" \
    bash "${MODULE_DIR}/init.sh" "${project}"

  assert_success
  refute_output --partial "UNEXPECTED"
  rm -rf "${sandbox}"
}

@test "_signoz_install_skills --if-missing skips when the skills landed meanwhile" {
  sandbox="$(mktemp -d)"
  mockbin="${sandbox}/mockbin"
  mkdir -p "${mockbin}" "${sandbox}/storage/signoz/skills/signoz-generating-queries"
  : > "${sandbox}/storage/signoz/skills/signoz-generating-queries/SKILL.md"

  # The re-check under the lock is what collapses parallel inits to one fetch.
  cat > "${mockbin}/npx" <<'MOCK'
#!/usr/bin/env bash
echo "UNEXPECTED npx invocation" >&2
exit 1
MOCK
  chmod +x "${mockbin}/npx"

  run env DEV_BOT_ROOT="${sandbox}" PATH="${mockbin}:${PATH}" bash -c \
    "source '${MODULE_DIR}/functions.sh'; _signoz_install_skills --if-missing"

  assert_success
  assert_output --partial "already installed"
  refute_output --partial "UNEXPECTED"
  rm -rf "${sandbox}"
}

@test "init.sh warns instead of failing when the fetch fails" {
  sandbox="$(mktemp -d)"
  project="${sandbox}/project"
  mockbin="${sandbox}/mockbin"
  mkdir -p "${mockbin}" "${project}"
  echo '{}' > "${sandbox}/.devbot.global.jsonc"
  echo '{}' > "${project}/.devbot.project.jsonc"

  # A broken npx must degrade to a warning:
  # init wires, it does not provision.
  cat > "${mockbin}/npx" <<'MOCK'
#!/usr/bin/env bash
echo "npx: network unreachable" >&2
exit 1
MOCK
  chmod +x "${mockbin}/npx"

  run env DEV_BOT_ROOT="${sandbox}" PATH="${mockbin}:${PATH}" \
    bash "${MODULE_DIR}/init.sh" "${project}"

  assert_success
  assert_output --partial "SigNoz agent skills not fetched into"
  refute [ -e "${sandbox}/storage/signoz/skills" ]
  rm -rf "${sandbox}"
}

@test "init.sh warns instead of reporting success when the swap fails" {
  sandbox="$(mktemp -d)"
  project="${sandbox}/project"
  mockbin="${sandbox}/mockbin"
  mkdir -p "${mockbin}" "${project}"
  echo '{}' > "${sandbox}/.devbot.global.jsonc"
  echo '{}' > "${project}/.devbot.project.jsonc"

  cat > "${mockbin}/npx" <<'MOCK'
#!/usr/bin/env bash
mkdir -p .agents/skills/signoz-generating-queries
: > .agents/skills/signoz-generating-queries/SKILL.md
exit 0
MOCK
  # The swap is the mv: failing it must never print "installed".
  cat > "${mockbin}/mv" <<'MOCK'
#!/usr/bin/env bash
echo "mv: permission denied" >&2
exit 1
MOCK
  chmod +x "${mockbin}/npx" "${mockbin}/mv"

  run env DEV_BOT_ROOT="${sandbox}" PATH="${mockbin}:${PATH}" \
    bash "${MODULE_DIR}/init.sh" "${project}"

  assert_success
  assert_output --partial "Could not swap the fetched skills"
  refute_output --partial "skills installed to"
  refute [ -e "${sandbox}/storage/signoz/skills" ]
  rm -rf "${sandbox}"
}

@test "init.sh restores a tree parked by an interrupted swap" {
  sandbox="$(mktemp -d)"
  project="${sandbox}/project"
  mockbin="${sandbox}/mockbin"
  mkdir -p "${mockbin}" "${project}" \
    "${sandbox}/storage/signoz/.skills.previous.999/skill-old"
  : > "${sandbox}/storage/signoz/.skills.previous.999/skill-old/SKILL.md"
  : > "${sandbox}/.devbot.global.jsonc"
  echo '{}' > "${project}/.devbot.project.jsonc"

  # The parked tree is valid: restoring it must not need a fetch.
  cat > "${mockbin}/npx" <<'MOCK'
#!/usr/bin/env bash
echo "UNEXPECTED npx invocation" >&2
exit 1
MOCK
  chmod +x "${mockbin}/npx"

  run env DEV_BOT_ROOT="${sandbox}" PATH="${mockbin}:${PATH}" \
    bash "${MODULE_DIR}/init.sh" "${project}"

  assert_success
  refute_output --partial "UNEXPECTED"
  [ -f "${sandbox}/storage/signoz/skills/skill-old/SKILL.md" ]
  refute [ -e "${sandbox}/storage/signoz/.skills.previous.999" ]
  rm -rf "${sandbox}"
}

@test "init.sh leaves the installed skills untouched when the lock is unavailable" {
  sandbox="$(mktemp -d)"
  project="${sandbox}/project"
  mockbin="${sandbox}/mockbin"
  mkdir -p "${mockbin}" "${project}" "${sandbox}/storage"
  : > "${sandbox}/.devbot.global.jsonc"
  echo '{}' > "${project}/.devbot.project.jsonc"

  # A file where the storage dir belongs makes the lock unopenable.
  : > "${sandbox}/storage/signoz"
  cat > "${mockbin}/npx" <<'MOCK'
#!/usr/bin/env bash
echo "UNEXPECTED npx invocation" >&2
exit 1
MOCK
  chmod +x "${mockbin}/npx"

  run env DEV_BOT_ROOT="${sandbox}" PATH="${mockbin}:${PATH}" \
    bash "${MODULE_DIR}/init.sh" "${project}"

  assert_success
  assert_output --partial "Could not lock"
  refute_output --partial "UNEXPECTED"
  rm -rf "${sandbox}"
}

@test "update.sh keeps the installed skills when the swap fails" {
  sandbox="$(mktemp -d)"
  mockbin="${sandbox}/mockbin"
  mkdir -p "${mockbin}" "${sandbox}/storage/signoz/skills/skill-old"
  : > "${sandbox}/storage/signoz/skills/skill-old/SKILL.md"

  cat > "${mockbin}/npx" <<'MOCK'
#!/usr/bin/env bash
mkdir -p .agents/skills/skill-new
: > .agents/skills/skill-new/SKILL.md
exit 0
MOCK
  # mv 1 parks the old tree, mv 2 fails, mv 3 restores it.
  cat > "${mockbin}/mv" <<MOCK
#!/usr/bin/env bash
n=0; f="${sandbox}/mv-count"
[[ -f "\$f" ]] && n=\$(cat "\$f")
n=\$((n + 1)); echo "\$n" > "\$f"
if [[ "\$n" -eq 2 ]]; then echo "mv: disk full" >&2; exit 1; fi
exec /bin/mv "\$@"
MOCK
  chmod +x "${mockbin}/npx" "${mockbin}/mv"

  run env DEV_BOT_ROOT="${sandbox}" PATH="${mockbin}:${PATH}" \
    bash "${MODULE_DIR}/update.sh"

  assert_success
  assert_output --partial "Could not swap the fetched skills"
  [ -f "${sandbox}/storage/signoz/skills/skill-old/SKILL.md" ]
  rm -rf "${sandbox}"
}

@test "the shipped global config disables signoz by default" {
  # The server ships wired-but-off: enabling the module must not drag a tool
  # schema a session may never use into every project (audit-77 FAIL-2 /
  # audit-78 N2). No container is started either way — this gate is about the
  # registered entry, not about a gateway.
  run python3 -c "
import sys
sys.path.insert(0, '${PROJECT_ROOT}/src/_shared')
from read_jsonc import load_jsonc
modules = load_jsonc('${PROJECT_ROOT}/.devbot.global.dist.jsonc').get('modules', {})
sys.exit(0 if modules.get('signoz') is False else 1)
"
  assert_success
}
