#!/usr/bin/env bats
# =============================================================================
# src/agentic/sonarqube/tests/sonarqube_tests.bats
# Tests for the sonarqube module (official SonarQube MCP server + official
# agent skills).
#
# The MCP server is the official `sonarsource/sonarqube-mcp` image run as one
# shared Streamable HTTP gateway per project; serve.mcp.sh ensures the container
# and bridges the harness's stdio JSON-RPC to it. The entry ships disabled on
# opencode (toggled at runtime) and is wired always-on on Claude Code.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../../.." && pwd)"
  SHARED_DIR="$(cd "${MODULE_DIR}/../../_shared" && pwd)"

  SANDBOX="$(mktemp -d)"
  printf '{}\n' > "${SANDBOX}/.devbot.global.jsonc"

  # A free consecutive port pair on the host: the tests assert allocation order
  # from the gateway base, and a live session's gateways may hold the default.
  PORT_BASE="$(python3 - <<'PY'
import socket
for _ in range(50):
    first = socket.socket()
    first.bind(("127.0.0.1", 0))
    base = first.getsockname()[1]
    second = socket.socket()
    try:
        second.bind(("127.0.0.1", base + 1))
        print(base)
        break
    except OSError:
        pass
    finally:
        first.close()
        second.close()
PY
)"
}

teardown() {
  [[ -n "${SANDBOX:-}" ]] && rm -rf "${SANDBOX}"
}

# ── MCP manifest ─────────────────────────────────────────────────────────────

@test "canonical mcp.json declares a docker-backed stdio server, wired but not started" {
  run python3 -c "
import json
m = json.load(open('${MODULE_DIR}/mcp.json'))['mcp']['sonarqube']
assert m['type'] == 'stdio', m
assert m['enabled'] is False, m
assert 'url' not in m, m
assert m['command'][0] == 'bash' and m['command'][1] == '-c', m
assert '{harness-dir}/sonarqube-serve.mcp.sh' in m['command'][2], m
assert m['env']['SONARQUBE_TOKEN'] == '{env:SONARQUBE_TOKEN}', m
print('MCP:OK')
"
  assert_success
  grep -qF 'MCP:OK' <<< "$output" || fail "canonical mcp.json shape wrong"
}

@test "the manifest raises the MCP startup timeout above opencode's 30 s default" {
  # Container boot plus analyzer sync measured at 29-46 s, so the default
  # startup timeout reports the enabled server as failed.
  run python3 -c "
import json
m = json.load(open('${MODULE_DIR}/mcp.json'))['mcp']['sonarqube']
assert m.get('timeout') == 120000, m
print('TIMEOUT:OK')
"
  assert_success
  grep -qF 'TIMEOUT:OK' <<< "$output" || fail "manifest startup timeout wrong"
}

@test "the manifest translates for both harnesses" {
  local tool="${PROJECT_ROOT}/src/_shared/mcp_translate.py"

  run python3 "$tool" "${MODULE_DIR}/mcp.json" opencode
  assert_success
  assert_output --partial '"type": "local"'
  assert_output --partial '.opencode/sonarqube-serve.mcp.sh'
  assert_output --partial '"enabled": false'
  assert_output --partial '{env:SONARQUBE_TOKEN}'

  run python3 "$tool" "${MODULE_DIR}/mcp.json" claudecode
  assert_success
  assert_output --partial '"type": "stdio"'
  assert_output --partial '.claude/sonarqube-serve.mcp.sh'
  assert_output --partial '${SONARQUBE_TOKEN}'
}

@test "the env presence check only requires the token once the server is on" {
  # The server ships wired-but-off, so its token is not required yet — requiring
  # it would make enabling the module alone prompt for a credential no session
  # launches. Switched on in the project's config, it is (the rule every
  # shipped-off server follows).
  run python3 "${PROJECT_ROOT}/src/_shared/mcp_env_refs.py" "${MODULE_DIR}/mcp.json"
  assert_success
  refute_output --partial 'SONARQUBE_TOKEN'

  local dir
  dir="$(mktemp -d)"
  printf '%s\n' '{"mcp":{"servers":{"sonarqube":{"disabled":false}}}}' >"${dir}/opencode.jsonc"
  run python3 "${PROJECT_ROOT}/src/_shared/mcp_env_refs.py" "${MODULE_DIR}/mcp.json" \
    --project "${dir}" --harness opencode-v2
  assert_success
  assert_output --partial 'sonarqube	SONARQUBE_TOKEN	SONARQUBE_TOKEN'

    rm -rf "${dir}"
}

# ── Lifecycle scripts ────────────────────────────────────────────────────────

@test "install/update/pre/init and the launcher exist, parse cleanly and are executable" {
  for s in install.sh update.sh pre.sh init.sh serve.mcp.sh down.sh; do
    [ -f "${MODULE_DIR}/$s" ]
    [ -x "${MODULE_DIR}/$s" ]
    run bash -n "${MODULE_DIR}/$s"
    assert_success
  done
}

@test "functions.sh sources the shared library" {
  run grep -q '_shared/functions.sh' "${MODULE_DIR}/functions.sh"
  assert_success
}

# ── Launcher (ensure + stdio⇄HTTP bridge) ──────────────────────────────────

_mockbin() {
  local mockbin="${SANDBOX}/mockbin"
  mkdir -p "${mockbin}"
  cat > "${mockbin}/docker" <<MOCK
#!/usr/bin/env bash
printf 'PWD=%s %s\n' "\$PWD" "\$*" >> "${SANDBOX}/docker.log"
state="${SANDBOX}/container.state"
case "\$1" in
  inspect)
    if [[ -f "\${state}" ]]; then cat "\${state}"; else exit 1; fi
    ;;
  start) echo true > "\${state}" ;;
  compose)
    case " \$* " in
      *" up "*) echo true > "\${state}" ;;
      *" down "*) rm -f "\${state}" ;;
    esac
    ;;
esac
exit 0
MOCK
  cat > "${mockbin}/curl" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK
  cat > "${mockbin}/bun" <<MOCK
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "${SANDBOX}/bun.log"
for v in SONARQUBE_ORG SONARQUBE_TOOLSETS SONARQUBE_READ_ONLY; do
  printf '%s=%s\n' "\$v" "\${!v:-}" >> "${SANDBOX}/bun.log"
done
MOCK
  chmod +x "${mockbin}/docker" "${mockbin}/curl" "${mockbin}/bun"
  printf '%s' "${mockbin}"
}

_make_project() {
  local dir="$1" name="${2:-$(basename "$1")}"
  mkdir -p "${dir}"
  printf '{ "project_name": "%s" }\n' "${name}" > "${dir}/.devbot.project.jsonc"
}

_launch() {
  local mockbin="$1" project="$2"
  shift 2
  run env PATH="${mockbin}:${PATH}" DEV_BOT_ROOT="${SANDBOX}" \
    SONARQUBE_TOKEN=tok_secret SONARQUBE_PORT_BASE="${PORT_BASE}" "$@" \
    bash -c "cd '${project}' && bash '${MODULE_DIR}/serve.mcp.sh'"
}

_compose_files() {
  find "${SANDBOX}/storage/sonarqube" -name docker-compose.yml -type f 2>/dev/null | sort
}

@test "serve.mcp.sh refuses to launch without SONARQUBE_TOKEN" {
  run env -u SONARQUBE_TOKEN bash "${MODULE_DIR}/serve.mcp.sh"
  assert_failure
  assert_output --partial 'FATAL: SONARQUBE_TOKEN is unset'
}

@test "serve.mcp.sh renders a per-project HTTP gateway and execs the bridge" {
  local mockbin project
  mockbin="$(_mockbin)"
  project="${SANDBOX}/work/my-app"
  _make_project "${project}" "my-app"

  _launch "${mockbin}" "${project}" SONARQUBE_URL=https://sonarqube.example.com
  assert_success
  # Nothing on stdout: the launcher's stdout belongs to the MCP protocol.
  [ -z "$output" ] || fail "launcher polluted the MCP stdout: $output"

  local compose token_override
  compose="$(find "${SANDBOX}/storage/sonarqube" -name docker-compose.yml | head -1)"
  [ -n "${compose}" ] || fail "no compose rendered"
  token_override="$(dirname "${compose}")/docker-compose.token.yml"
  cat "${compose}"

  grep -qE '^  sonarqube-mcp-my-app-[0-9a-f]{16}-[0-9a-f]{16}:$' "${compose}" \
    || fail "per-project service key missing"
  grep -qE 'container_name: dev-bot-sonarqube-mcp-my-app-[0-9a-f]{16}-[0-9a-f]{16}$' "${compose}" \
    || fail "container name lacks project slug suffix"
  grep -Fxq 'name: devbot' "${compose}" || fail "compose project devbot missing"
  grep -q '    image: sonarsource/sonarqube-mcp:' "${compose}" || fail "image missing"
  grep -Fxq '    pull_policy: missing' "${compose}" || fail "lazy pull missing"
  grep -Fq "      - \"127.0.0.1:${PORT_BASE}:8080\"" "${compose}" || fail "published port missing"
  grep -Fq "        source: \"${project}\"" "${compose}" || fail "workspace mount missing"
  grep -Fq '        target: /app/mcp-workspace' "${compose}" || fail "workspace target missing"
  grep -Fq '        read_only: true' "${compose}" || fail "workspace mount not read-only"
  grep -Fq '        source: devbot-sonarqube-mcp-storage' "${compose}" \
    || fail "shared analyzer volume missing"
  grep -Fq '        target: /app/storage' "${compose}" || fail "storage target missing"
  grep -Fq '    name: devbot-sonarqube-mcp-storage' "${compose}" \
    || fail "shared analyzer volume not declared at top level"
  grep -Fq '      SONARQUBE_TRANSPORT: http' "${compose}" || fail "HTTP transport missing"
  grep -Fq '      SONARQUBE_URL: "https://sonarqube.example.com"' "${compose}" || fail "URL missing"
  refute grep -Fq 'SONARQUBE_TOKEN' "${compose}"
  grep -Fq '      com.devbot.ephemeral: "true"' "${compose}" || fail "ephemeral label missing"
  refute grep -Fq 'tok_secret' "${compose}"
  refute grep -Fq 'tok_secret' "${SANDBOX}/docker.log"
  grep -Fq '      SONARQUBE_TOKEN: "${SONARQUBE_TOKEN}"' "${token_override}" \
    || fail "token override not rendered"
  refute grep -Fq 'tok_secret' "${token_override}"

  grep -qE "compose -f ${compose} -f ${token_override} up -d --no-deps$" "${SANDBOX}/docker.log" \
    || fail "compose up not invoked for the rendered file"
  grep -Fq "PWD=$(dirname "${compose}")" "${SANDBOX}/docker.log" || fail "compose not run in runtime dir"
  grep -q 'bridge.ts' "${SANDBOX}/bun.log" || fail "bridge not exec'd"
  grep -Fq "http://127.0.0.1:${PORT_BASE}/mcp" "${SANDBOX}/bun.log" || fail "bridge URL wrong"
}

@test "serve.mcp.sh persists each project's port and allocates the next one" {
  local mockbin first second
  mockbin="$(_mockbin)"
  first="${SANDBOX}/work/alpha"
  second="${SANDBOX}/work/beta"
  _make_project "${first}" "alpha"
  _make_project "${second}" "beta"

  _launch "${mockbin}" "${first}"
  assert_success
  _launch "${mockbin}" "${second}"
  assert_success
  _launch "${mockbin}" "${first}"
  assert_success

  local first_port second_port
  first_port="$(cat "${SANDBOX}/storage/sonarqube"/alpha-*/port)"
  second_port="$(cat "${SANDBOX}/storage/sonarqube"/beta-*/port)"
  [ "${first_port}" = "${PORT_BASE}" ] || fail "first project port wrong: ${first_port}"
  [ "${second_port}" = "$((PORT_BASE + 1))" ] || fail "second project port wrong: ${second_port}"

  local first_compose second_compose
  first_compose="$(find "${SANDBOX}/storage/sonarqube" -path '*/alpha-*/docker-compose.yml')"
  second_compose="$(find "${SANDBOX}/storage/sonarqube" -path '*/beta-*/docker-compose.yml')"
  grep -Fq "127.0.0.1:${PORT_BASE}:8080" "${first_compose}" || fail "first project did not keep its port"
  grep -qE '^  sonarqube-mcp-alpha-[0-9a-f]{16}-[0-9a-f]{16}:$' "${first_compose}" \
    || fail "alpha service key missing"
  grep -qE '^  sonarqube-mcp-beta-[0-9a-f]{16}-[0-9a-f]{16}:$' "${second_compose}" \
    || fail "beta service key missing"
  grep -Fc 'compose -f' "${SANDBOX}/docker.log" | grep -qx 2 || fail "expected two compose creations"
}

@test "serve.mcp.sh shares a gateway per token and isolates a different token" {
  local mockbin project
  mockbin="$(_mockbin)"
  project="${SANDBOX}/work/token"
  _make_project "${project}" "token"

  _launch "${mockbin}" "${project}"
  assert_success
  _launch "${mockbin}" "${project}"
  assert_success
  grep -Fc 'compose -f' "${SANDBOX}/docker.log" | grep -qx 1 \
    || fail "same token recreated the shared gateway"

  _launch "${mockbin}" "${project}" SONARQUBE_TOKEN=tok_other
  assert_success
  grep -Fc 'compose -f' "${SANDBOX}/docker.log" | grep -qx 2 \
    || fail "different token did not get its own gateway"
  local n
  n="$(find "${SANDBOX}/storage/sonarqube" -path '*/token-*/docker-compose.yml' | wc -l)"
  [ "${n}" -eq 2 ] || fail "expected two token-isolated gateways, got ${n}"
}

@test "serve.mcp.sh escapes dollar signs in rendered mount paths" {
  local mockbin project compose expected
  mockbin="$(_mockbin)"
  project="${SANDBOX}/work/weird\$dir"
  _make_project "${project}" "weird"

  _launch "${mockbin}" "${project}"
  assert_success
  compose="$(find "${SANDBOX}/storage/sonarqube" -path '*/weird-*/docker-compose.yml' | head -1)"
  expected="$(printf '%s' "${project}" | sed 's/\$/$$/g')"
  grep -Fq "        source: \"${expected}\"" "${compose}" \
    || fail "dollar sign in path not escaped for compose"
}

@test "serve.mcp.sh mounts the project read-only by default; honours mount switches" {
  local mockbin project compose
  mockbin="$(_mockbin)"
  project="${SANDBOX}/work/mounts"
  _make_project "${project}" "mounts"

  _launch "${mockbin}" "${project}"
  assert_success
  compose="$(find "${SANDBOX}/storage/sonarqube" -path '*/mounts-*/docker-compose.yml' | head -1)"
  grep -Fq "        read_only: true" "${compose}" || fail "default mount not read-only"

  _launch "${mockbin}" "${project}" SONARQUBE_WORKSPACE_MODE=rw
  assert_success
  grep -Fq "        read_only: false" "${compose}" || fail "rw mount not honoured"

  _launch "${mockbin}" "${project}" SONARQUBE_WORKSPACE_MOUNT=false
  assert_success
  refute grep -Fq "target: /app/mcp-workspace" "${compose}"
}

@test "serve.mcp.sh keeps per-session settings out of the shared compose" {
  local mockbin project compose
  mockbin="$(_mockbin)"
  project="${SANDBOX}/work/envs"
  _make_project "${project}" "envs"

  _launch "${mockbin}" "${project}" \
    SONARQUBE_ORG=my-org \
    SONARQUBE_PROJECT_KEY=my-project \
    SONARQUBE_TOOLSETS=issues,quality-gates \
    SONARQUBE_READ_ONLY=true
  assert_success
  compose="$(find "${SANDBOX}/storage/sonarqube" -path '*/envs-*/docker-compose.yml' | head -1)"
  grep -Fq '      SONARQUBE_PROJECT_KEY: "my-project"' "${compose}" \
    || fail "container-level project key not rendered"
  for v in SONARQUBE_ORG SONARQUBE_TOOLSETS SONARQUBE_READ_ONLY; do
    refute grep -Fq "${v}" "${compose}"
  done
  grep -Fq 'SONARQUBE_ORG=my-org' "${SANDBOX}/bun.log" || fail "ORG not passed to bridge"
  grep -Fq 'SONARQUBE_TOOLSETS=issues,quality-gates' "${SANDBOX}/bun.log" \
    || fail "TOOLSETS not passed to bridge"
  grep -Fq 'SONARQUBE_READ_ONLY=true' "${SANDBOX}/bun.log" || fail "READ_ONLY not passed to bridge"

  local bare="${SANDBOX}/work/envs-bare"
  _make_project "${bare}" "envs-bare"
  _launch "${mockbin}" "${bare}"
  assert_success
  local bare_compose
  bare_compose="$(find "${SANDBOX}/storage/sonarqube" -path '*/envs-bare-*/docker-compose.yml' | head -1)"
  refute grep -Fq 'SONARQUBE_PROJECT_KEY:' "${bare_compose}"
}

@test "serve.mcp.sh refuses to switch a project's SONARQUBE_URL in place" {
  local mockbin project
  mockbin="$(_mockbin)"
  project="${SANDBOX}/work/switch"
  _make_project "${project}" "switch"

  _launch "${mockbin}" "${project}" SONARQUBE_URL=https://sonarqube-a.example.com
  assert_success
  _launch "${mockbin}" "${project}" SONARQUBE_URL=https://sonarqube-b.example.com
  assert_failure
  assert_output --partial 'different SONARQUBE_URL'
}

@test "down.sh clears the recorded gateway identity so a URL switch works" {
  local mockbin project compose
  mockbin="$(_mockbin)"
  project="${SANDBOX}/work/after-down"
  _make_project "${project}" "after-down"

  _launch "${mockbin}" "${project}" SONARQUBE_URL=https://sonarqube-a.example.com
  assert_success
  run env PATH="${mockbin}:${PATH}" DEV_BOT_ROOT="${SANDBOX}" bash "${MODULE_DIR}/down.sh"
  assert_success

  _launch "${mockbin}" "${project}" SONARQUBE_URL=https://sonarqube-b.example.com
  assert_success
  compose="$(find "${SANDBOX}/storage/sonarqube" -path '*/after-down-*/docker-compose.yml' | head -1)"
  grep -Fq '      SONARQUBE_URL: "https://sonarqube-b.example.com"' "${compose}" \
    || fail "URL switch after down was not applied"
}

@test "serve.mcp.sh reallocates a persisted port taken while the gateway was stopped" {
  local mockbin project ready pid
  mockbin="$(_mockbin)"
  project="${SANDBOX}/work/retaken"
  _make_project "${project}" "retaken"

  _launch "${mockbin}" "${project}"
  assert_success
  [ "$(cat "${SANDBOX}/storage/sonarqube"/retaken-*/port)" = "${PORT_BASE}" ] \
    || fail "initial allocation not ${PORT_BASE}"
  # Container stopped but persisted port still recorded.
  echo false > "${SANDBOX}/container.state"

  ready="${SANDBOX}/listener-ready"
  python3 -c '
import socket, sys, time
s = socket.socket()
s.bind(("127.0.0.1", int(sys.argv[2])))
s.listen(1)
open(sys.argv[1], "w").close()
time.sleep(30)
' "${ready}" "${PORT_BASE}" &
  pid=$!
  local i
  for i in $(seq 1 50); do
    [[ -f "${ready}" ]] && break
    sleep 0.1
  done
  _launch "${mockbin}" "${project}"
  kill "${pid}" 2>/dev/null || true
  wait "${pid}" 2>/dev/null || true
  assert_success
  [ "$(cat "${SANDBOX}/storage/sonarqube"/retaken-*/port)" = "$((PORT_BASE + 1))" ] \
    || fail "retaken persisted port was not reallocated"
}

@test "serve.mcp.sh reclaims a stale port allocation" {
  local mockbin stale project
  mockbin="$(_mockbin)"
  stale="${SANDBOX}/storage/sonarqube/old-12345678"
  mkdir -p "${stale}"
  printf '%s' "${PORT_BASE}" > "${stale}/port"
  printf '%s/does-not-exist' "${SANDBOX}" > "${stale}/project"
  project="${SANDBOX}/work/reclaim"
  _make_project "${project}" "reclaim"

  _launch "${mockbin}" "${project}"
  assert_success
  [ "$(cat "${SANDBOX}/storage/sonarqube"/reclaim-*/port)" = "${PORT_BASE}" ] \
    || fail "stale allocation was not reclaimed"
}

@test "serve.mcp.sh skips a port already bound on the host" {
  local mockbin project ready pid
  mockbin="$(_mockbin)"
  project="${SANDBOX}/work/bound"
  _make_project "${project}" "bound"
  ready="${SANDBOX}/listener-ready"
  python3 -c '
import socket, sys, time
s = socket.socket()
s.bind(("127.0.0.1", int(sys.argv[2])))
s.listen(1)
open(sys.argv[1], "w").close()
time.sleep(30)
' "${ready}" "${PORT_BASE}" &
  pid=$!
  local i
  for i in $(seq 1 50); do
    [[ -f "${ready}" ]] && break
    sleep 0.1
  done

  _launch "${mockbin}" "${project}"
  kill "${pid}" 2>/dev/null || true
  wait "${pid}" 2>/dev/null || true
  assert_success
  [ "$(cat "${SANDBOX}/storage/sonarqube"/bound-*/port)" = "$((PORT_BASE + 1))" ] \
    || fail "bound port was not skipped"
}

@test "serve.mcp.sh honours SONARQUBE_MCP_IMAGE" {
  local mockbin project compose
  mockbin="$(_mockbin)"
  project="${SANDBOX}/work/image"
  _make_project "${project}" "image"

  _launch "${mockbin}" "${project}" \
    SONARQUBE_MCP_IMAGE="registry.example.com/sonarqube-mcp:custom"
  assert_success
  compose="$(find "${SANDBOX}/storage/sonarqube" -path '*/image-*/docker-compose.yml' | head -1)"
  grep -Fxq '    image: registry.example.com/sonarqube-mcp:custom' "${compose}" \
    || fail "image override ignored"
}

@test "a polyrepo session mounts every registered project read-only" {
  local mockbin poly core_a core_b api h_a h_b compose
  mockbin="$(_mockbin)"
  poly="${SANDBOX}/poly"
  core_a="${SANDBOX}/repos/core"
  core_b="${SANDBOX}/other/core"
  api="${SANDBOX}/repos/api"
  mkdir -p "${poly}"
  printf '{ "project_name": "poly", "workspace": { "type": "polyrepo" } }\n' \
    > "${poly}/.devbot.project.jsonc"
  _make_project "${core_a}" "core"
  _make_project "${core_b}" "core"
  _make_project "${api}" "api"
  printf '{ "projects": ["%s", "%s", "%s"] }\n' \
    "${core_a}" "${core_b}" "${api}" > "${SANDBOX}/.devbot.global.jsonc"

  _launch "${mockbin}" "${poly}"
  assert_success
  compose="$(find "${SANDBOX}/storage/sonarqube" -name docker-compose.yml | head -1)"

  h_a="$(printf '%s' "${core_a}" | python3 -c 'import hashlib,sys; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest()[:16])')"
  h_b="$(printf '%s' "${core_b}" | python3 -c 'import hashlib,sys; print(hashlib.sha256(sys.stdin.buffer.read()).hexdigest()[:16])')"
  grep -Fq "        source: \"${core_a}\"" "${compose}" || fail "first child source missing"
  grep -Fq "        target: /app/mcp-workspace/core-${h_a}" "${compose}" \
    || fail "first colliding child mount wrong"
  grep -Fq "        source: \"${core_b}\"" "${compose}" || fail "second child source missing"
  grep -Fq "        target: /app/mcp-workspace/core-${h_b}" "${compose}" \
    || fail "second colliding child mount wrong"
  grep -Fq "        source: \"${api}\"" "${compose}" || fail "child source missing"
  grep -Fq "        target: /app/mcp-workspace/api" "${compose}" \
    || fail "child mount missing"
  grep -Fq "        source: \"${poly}\"" "${compose}" || fail "session project source missing"
  grep -Fq "        target: /app/mcp-workspace/poly" "${compose}" \
    || fail "session project mount missing"
}

@test "serve.mcp.sh reports a gateway that never answers its health probe" {
  local mockbin project
  mockbin="$(_mockbin)"
  cat > "${mockbin}/curl" <<'MOCK'
#!/usr/bin/env bash
exit 7
MOCK
  chmod +x "${mockbin}/curl"
  project="${SANDBOX}/work/sick"
  _make_project "${project}" "sick"

  _launch "${mockbin}" "${project}" SONARQUBE_READY_TIMEOUT=1
  assert_failure
  assert_output --partial 'FATAL: sonarqube gateway did not become healthy'
}

@test "serve.mcp.sh fails clearly when docker is missing" {
  local mockbin
  mockbin="$(mktemp -d)"
  _empty_path_with "${mockbin}"

  run env PATH="${mockbin}" SONARQUBE_TOKEN=tok bash "${MODULE_DIR}/serve.mcp.sh"
  assert_failure
  assert_output --partial 'FATAL: docker is required'

  rm -rf "${mockbin}"
}

# A PATH holding only the builtins' helpers: docker is absent, everything the
# scripts source still resolves.
_empty_path_with() {
  local dir="$1"
  shift
  ln -s "$(command -v bash)" "${dir}/bash"
  ln -s "$(command -v dirname)" "${dir}/dirname"
}

@test "down.sh stops every rendered gateway compose" {
  local mockbin dir1 dir2
  mockbin="$(_mockbin)"
  dir1="${SANDBOX}/storage/sonarqube/alpha-12345678"
  dir2="${SANDBOX}/storage/sonarqube/beta-87654321"
  mkdir -p "${dir1}" "${dir2}"
  printf 'name: devbot\n' > "${dir1}/docker-compose.yml"
  printf 'name: devbot\n' > "${dir2}/docker-compose.yml"

  run env PATH="${mockbin}:${PATH}" DEV_BOT_ROOT="${SANDBOX}" bash "${MODULE_DIR}/down.sh"
  assert_success
  grep -Fq "compose -f ${dir1}/docker-compose.yml down" "${SANDBOX}/docker.log" \
    || fail "first compose not stopped"
  grep -Fq "compose -f ${dir2}/docker-compose.yml down" "${SANDBOX}/docker.log" \
    || fail "second compose not stopped"
}

@test "down.sh skips quietly when no gateway was rendered" {
  local mockbin
  mockbin="$(_mockbin)"

  run env PATH="${mockbin}:${PATH}" DEV_BOT_ROOT="${SANDBOX}" bash "${MODULE_DIR}/down.sh"
  assert_success
  if [[ -f "${SANDBOX}/docker.log" ]]; then
    refute grep -Fq 'compose -f' "${SANDBOX}/docker.log"
  fi
}

@test "install.sh fails clearly when docker is missing" {
  local mockbin
  mockbin="$(mktemp -d)"
  _empty_path_with "${mockbin}"

  run env PATH="${mockbin}" bash "${MODULE_DIR}/install.sh"
  assert_failure
  assert_output --partial 'docker is required'

  rm -rf "${mockbin}"
}

@test "install.sh fails clearly when bun is missing" {
  local mockbin
  mockbin="$(mktemp -d)"
  _empty_path_with "${mockbin}"
  printf '#!/usr/bin/env bash\necho "Docker version test"\n' > "${mockbin}/docker"
  chmod +x "${mockbin}/docker"

  run env PATH="${mockbin}" bash "${MODULE_DIR}/install.sh"
  assert_failure
  assert_output --partial 'bun is required'

  rm -rf "${mockbin}"
}

# ── Image install / update ──────────────────────────────────────────────────

@test "install.sh verifies docker and never pulls an image (install stays cheap)" {
  local mockbin marker
  mockbin="$(mktemp -d)"
  marker="$(mktemp)"
  rm -f "${marker}"
  cat > "${mockbin}/docker" <<MOCK
#!/usr/bin/env bash
case "\$1" in
  --version) echo "Docker version test" ;;
  pull) touch "${marker}"; exit 0 ;;
  *) exit 0 ;;
esac
MOCK
  chmod +x "${mockbin}/docker"

  run env PATH="${mockbin}:${PATH}" bash "${MODULE_DIR}/install.sh"
  assert_success
  assert_output --partial 'pulled on the first MCP start'
  [ ! -e "${marker}" ]

  rm -rf "${mockbin}"
}

# A sandbox copy gives update.sh a private versions.env to rewrite. The live pin
# is machine-local (gitignored), so seed a known-old one: the bump must stay
# observable whatever this machine's own pin happens to be.
_make_update_sandbox() {
  SANDBOX="$(mktemp -d)"
  MODULE_COPY="${SANDBOX}/src/agentic/sonarqube"
  mkdir -p "${MODULE_COPY}"
  cp -r "${MODULE_DIR}/." "${MODULE_COPY}/"
  rm -f "${MODULE_COPY}/versions.env"
  sed 's/^SONARQUBE_MCP_IMAGE_TAG=.*/SONARQUBE_MCP_IMAGE_TAG=1.0.0.1/' \
    "${MODULE_COPY}/versions.env.dist" > "${MODULE_COPY}/versions.env"
  ln -s "${SHARED_DIR}" "${SANDBOX}/src/_shared"
  MOCKBIN="${SANDBOX}/mockbin"
  mkdir -p "${MOCKBIN}"
}

# The registry + docker mocks the bump path needs: one newer 1.x tag published.
_mock_bump_registry() {
  cat > "${MOCKBIN}/curl" <<'MOCK'
#!/usr/bin/env bash
cat <<'JSON'
{"results":[{"name":"latest"},{"name":"2026.5.1"},{"name":"1.30.0.4763"},{"name":"1.31.2.5000"}]}
JSON
MOCK
  cat > "${MOCKBIN}/docker" <<'MOCK'
#!/usr/bin/env bash
case "$1" in
  --version) echo "Docker version test" ;;
  image) exit 0 ;;
  pull) exit 0 ;;
  *) exit 0 ;;
esac
MOCK
  chmod +x "${MOCKBIN}/curl" "${MOCKBIN}/docker"
}

@test "update.sh bumps the pin from Docker Hub and pulls the new image" {
  _make_update_sandbox
  _mock_bump_registry

  run env PATH="${MOCKBIN}:${PATH}" bash "${MODULE_COPY}/update.sh"
  assert_success
  grep -q '^SONARQUBE_MCP_IMAGE_TAG=1\.31\.2\.5000$' "${MODULE_COPY}/versions.env" \
    || fail "pin was not bumped to the newest 1.x tag"
  # The shipped default is a tracked file: the bump must never touch it.
  grep -q '^SONARQUBE_MCP_IMAGE_TAG=1\.30\.0\.4763$' "${MODULE_COPY}/versions.env.dist" \
    || fail "update.sh rewrote the shipped default instead of the live pin"

  rm -rf "${SANDBOX}"
}

@test "update.sh seeds the live pin when the machine has none" {
  # A fresh checkout carries only the shipped default (the live pin is
  # gitignored), so the writer has to create the file it is about to rewrite.
  _make_update_sandbox
  rm -f "${MODULE_COPY}/versions.env"
  _mock_bump_registry

  run env PATH="${MOCKBIN}:${PATH}" bash "${MODULE_COPY}/update.sh"
  assert_success
  [ -f "${MODULE_COPY}/versions.env" ]
  grep -q '^SONARQUBE_MCP_IMAGE_TAG=1\.31\.2\.5000$' "${MODULE_COPY}/versions.env" \
    || fail "the seeded live pin was not bumped"
  run ls "${MODULE_COPY}/versions.env.tmp"
  [ "$status" -ne 0 ]

  rm -rf "${SANDBOX}"
}

@test "update.sh keeps the pin when the registry cannot be reached" {
  _make_update_sandbox
  local before
  before="$(grep '^SONARQUBE_MCP_IMAGE_TAG=' "${MODULE_COPY}/versions.env")"
  cat > "${MOCKBIN}/curl" <<'MOCK'
#!/usr/bin/env bash
exit 1
MOCK
  cat > "${MOCKBIN}/docker" <<'MOCK'
#!/usr/bin/env bash
case "$1" in
  --version) echo "Docker version test" ;;
  image) exit 0 ;;
  *) exit 0 ;;
esac
MOCK
  chmod +x "${MOCKBIN}/curl" "${MOCKBIN}/docker"

  run env PATH="${MOCKBIN}:${PATH}" bash "${MODULE_COPY}/update.sh"
  assert_success
  assert_output --partial 'keeping the existing pin'
  [ "$(grep '^SONARQUBE_MCP_IMAGE_TAG=' "${MODULE_COPY}/versions.env")" = "${before}" ]

  rm -rf "${SANDBOX}"
}

@test "update.sh keeps the pin when the candidate image manifest is unavailable" {
  _make_update_sandbox
  local before
  before="$(grep '^SONARQUBE_MCP_IMAGE_TAG=' "${MODULE_COPY}/versions.env")"
  cat > "${MOCKBIN}/curl" <<'MOCK'
#!/usr/bin/env bash
cat <<'JSON'
{"results":[{"name":"latest"},{"name":"1.31.2.5000"}]}
JSON
MOCK
  cat > "${MOCKBIN}/docker" <<'MOCK'
#!/usr/bin/env bash
case "$1" in
  --version) echo "Docker version test" ;;
  manifest) exit 1 ;;
  *) exit 0 ;;
esac
MOCK
  chmod +x "${MOCKBIN}/curl" "${MOCKBIN}/docker"

  run env PATH="${MOCKBIN}:${PATH}" bash "${MODULE_COPY}/update.sh"
  assert_success
  assert_output --partial 'keeping the existing pin'
  [ "$(grep '^SONARQUBE_MCP_IMAGE_TAG=' "${MODULE_COPY}/versions.env")" = "${before}" ]

  rm -rf "${SANDBOX}"
}

# ── Per-project init ────────────────────────────────────────────────────────

@test "init.sh symlinks the launcher into the selected harness" {
  local sandbox project mockbin
  sandbox="$(mktemp -d)"
  project="${sandbox}/project"
  mockbin="${sandbox}/mockbin"
  mkdir -p "${project}" "${mockbin}"
  printf '{ "harness": "opencode" }\n' > "${project}/.devbot.project.jsonc"
  cat > "${mockbin}/docker" <<'MOCK'
#!/usr/bin/env bash
case "$1" in
  --version) echo "Docker version test" ;;
  image) exit 0 ;;
  *) exit 0 ;;
esac
MOCK
  chmod +x "${mockbin}/docker"

  run env PATH="${mockbin}:${PATH}" bash "${MODULE_DIR}/init.sh" "${project}"
  assert_success
  # Declared by the module; the harness creates the link (harness_assets_tests).
  run python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert any(a['name']==sys.argv[2] for a in d.get('mcp',[])), d" "$(dirname "$(dirname "$BATS_TEST_FILENAME")")/harness-assets.json" "sonarqube-serve.mcp.sh"
  assert_success
  [ ! -e "${project}/.claude/sonarqube-serve.mcp.sh" ]

  # The other harness is wired only once it is the selected one.
  printf '{ "harness": "claudecode" }\n' > "${project}/.devbot.project.jsonc"
  run env PATH="${mockbin}:${PATH}" bash "${MODULE_DIR}/init.sh" "${project}"
  assert_success
  # Declared by the module; the harness creates the link (harness_assets_tests).
  run python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert any(a['name']==sys.argv[2] for a in d.get('mcp',[])), d" "$(dirname "$(dirname "$BATS_TEST_FILENAME")")/harness-assets.json" "sonarqube-serve.mcp.sh"
  assert_success

  rm -rf "${sandbox}"
}

@test "init.sh wires only the selected harness" {
  local sandbox project mockbin
  sandbox="$(mktemp -d)"
  project="${sandbox}/project"
  mockbin="${sandbox}/mockbin"
  mkdir -p "${project}" "${mockbin}"
  printf '{ "harness": "claudecode" }\n' > "${project}/.devbot.project.jsonc"
  cat > "${mockbin}/docker" <<'MOCK'
#!/usr/bin/env bash
case "$1" in
  --version) echo "Docker version test" ;;
  image) exit 0 ;;
  *) exit 0 ;;
esac
MOCK
  chmod +x "${mockbin}/docker"

  run env PATH="${mockbin}:${PATH}" bash "${MODULE_DIR}/init.sh" "${project}"
  assert_success
  [ ! -e "${project}/.opencode/sonarqube-serve.mcp.sh" ]
  # Declared by the module; the harness creates the link (harness_assets_tests).
  run python3 -c "import json,sys; d=json.load(open(sys.argv[1])); assert any(a['name']==sys.argv[2] for a in d.get('mcp',[])), d" "$(dirname "$(dirname "$BATS_TEST_FILENAME")")/harness-assets.json" "sonarqube-serve.mcp.sh"
  assert_success

  rm -rf "${sandbox}"
}

# ── Official skills + global default ────────────────────────────────────────

@test "external-modules.json declares the official SonarQube agent-plugins skills" {
  run python3 -c "
import json
d = json.load(open('${MODULE_DIR}/external-modules.json'))
m = d['sonarqube-agent-plugins']
assert m['url'] == 'https://github.com/SonarSource/sonarqube-agent-plugins.git', m
assert m['paths']['skills'] == 'skills', m
print('SKILLS:OK')
"
  assert_success
  grep -qF 'SKILLS:OK' <<< "$output" || fail "external-modules declaration wrong"
}

@test "the distributed global config ships sonarqube disabled by default" {
  run python3 -c "
import sys
sys.path.insert(0, '${PROJECT_ROOT}/src/_shared')
from read_jsonc import load_jsonc
d = load_jsonc('${PROJECT_ROOT}/.devbot.global.dist.jsonc')
assert d['modules']['sonarqube'] is False, d['modules']
print('GLOBAL:OK')
"
  assert_success
  grep -qF 'GLOBAL:OK' <<< "$output" || fail "dist must ship sonarqube: false"
}

@test "docs.md has the required description and declares the MCP server" {
  [ -f "${MODULE_DIR}/docs.md" ]
  run grep -qE '^description: ' "${MODULE_DIR}/docs.md"
  assert_success
  run grep -qE '^  sonarqube: ' "${MODULE_DIR}/docs.md"
  assert_success
}
