#!/usr/bin/env bats
# =============================================================================
# src/agentic/codebase-memory/tests/codebase-memory_tests.bats
# Tests for the codebase-memory module (MCP-based, no local tool, no plugin).
#
# The module wraps the codebase-memory-mcp native binary (npm package
# codebase-memory-mcp) as the opencode/claudecode codebase engine. Unlike its
# sibling opencodebase-index (opencode PLUGIN integration), codebase-memory is a
# plain MCP server registered on both harnesses — hence a single canonical
# mcp.json EXISTS and plugin.opencode.json MUST NOT.
#
# Since the shared-gateway work the canonical manifest declares an http URL: the
# server runs once per machine in a docker compose container (bridged from stdio
# by mcp-proxy) and every harness instance connects to it over
# streamable-http at /mcp.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../../.." && pwd)"
}

teardown() {
  # The session-start index tests run a stub gateway as a background process.
  if [ -n "${STUB_PID:-}" ]; then
    kill "${STUB_PID}" 2>/dev/null || true
    wait "${STUB_PID}" 2>/dev/null || true
  fi
  [ -n "${SANDBOX:-}" ] && rm -rf "${SANDBOX}" 2>/dev/null || true
}

# ── Module structure ──────────────────────────────────────────────────────────

@test "MCP integration is a single canonical mcp.json, not a plugin" {
  # codebase-memory is registered as a plain MCP server on both harnesses
  # (upstream ships no opencode plugin). Inverse of opencodebase-index, which
  # registers as a plugin and deliberately has no MCP registration on opencode.
  # The manifest's transport is http (shared gateway) — asserted in its own test.
  local mcp_config="$MODULE_DIR/mcp.json"
  [ -f "$mcp_config" ]
  # The per-harness manifest pair was consolidated into one canonical file.
  [ ! -f "$MODULE_DIR/mcp.opencode.json" ]
  [ ! -f "$MODULE_DIR/mcp.claudecode.json" ]
  [ ! -f "$MODULE_DIR/plugin.opencode.json" ]
  run grep -q '"codebase-memory"' "$mcp_config"
  assert_success
}

@test "canonical mcp.json declares the codebase-memory key as a shared http gateway" {
  run python3 -c "
import json
d = json.load(open('${MODULE_DIR}/mcp.json'))
m = d['mcp']['codebase-memory']
assert m['type'] == 'http', m
assert m['url'] == 'http://127.0.0.1:18504/mcp', m
assert 'command' not in m, m
assert m['enabled'] is True, m
print('MCP:OK')
"
  assert_success
  grep -qF 'MCP:OK' <<< "$output" || fail "canonical mcp.json shape wrong"
}

@test "functions.sh sources the shared library (no Ollama models declared)" {
  # Unlike opencodebase-index (LOCAL_MODELS=(nomic-embed-text)), this module
  # bundles its embeddings in the native binary — nothing to pull from Ollama.
  run grep -c 'LOCAL_MODELS' "$MODULE_DIR/functions.sh"
  assert_equal "$output" "0"
  run grep -q '_shared/functions.sh' "$MODULE_DIR/functions.sh"
  assert_success
}

# ── Module structure (continued) ─────────────────────────────────────────────

@test "the module ships no host-side lifecycle scripts" {
  # There is nothing to install or update on the host: the server runs in the
  # gateway container and the index goes through it over MCP, so the npm binary
  # and its install/update/pre/init plumbing were removed. `_run_service_scripts`
  # skips a module whose script file is absent.
  local script
  for script in pre.sh install.sh init.sh update.sh; do
    [ ! -f "$MODULE_DIR/$script" ] || fail "$script should have been removed"
  done
}

@test "docker-compose.yml declares the shared gateway on the 18500+ block" {
  local compose="$MODULE_DIR/docker-compose.yml"
  [ -f "$compose" ]
  # Host-local port mapping only — never exposed off the machine.
  run grep -q '127.0.0.1:18504:18504' "$compose"
  assert_success
  # Every dev-bot compose file declares the same project name.
  run grep -q 'name: devbot' "$compose"
  assert_success
}

@test "docker-compose.yml builds locally instead of pulling (audit-80 N9)" {
  local compose="$MODULE_DIR/docker-compose.yml"
  # The image is local-only; a default pull_policy makes compose attempt a
  # registry pull first, logging "pull access denied" on every up.
  run grep -q 'pull_policy: build' "$compose"
  assert_success
}

@test "docker-compose.yml stores the index on a named volume, not a host bind" {
  local compose="$MODULE_DIR/docker-compose.yml"
  # A host bind mount is fatal on Docker Desktop for macOS: a container chmod on
  # it is emulated as `user.containers.override_stat: 0:0:<mode>` whatever uid
  # the container runs as, and the server's private-directory check then reads
  # the directory back as root-owned and refuses to start. A named volume lives
  # on the VM's own filesystem, where chmod is a real syscall.
  run grep -qE '^      - devbot-codebase-memory-store:/srv/cbm$' "$compose"
  assert_success
  run grep -q 'codebase-memory-mcp:\${HOME}/.cache/codebase-memory-mcp' "$compose"
  assert_failure
  run grep -qE '^  devbot-codebase-memory-store:$' "$compose"
  assert_success
  # The repos are still visible at their real host paths, read-only.
  run grep -q 'source: \${CODEBASE_MEMORY_ROOT:-\$HOME}' "$compose"
  assert_success
}

@test "the gateway fixes the store's ownership then drops to DEV_UID" {
  local compose="$MODULE_DIR/docker-compose.yml"
  local df="$MODULE_DIR/Dockerfile"
  local ep="$MODULE_DIR/entrypoint.sh"
  # The volume's owner cannot be baked into the image (the host uid is only
  # known at run time) and the server validates that it owns the store — so the
  # container starts as root only long enough to chown it, then drops.
  [ -f "$ep" ]
  run grep -q 'chown' "$ep"
  assert_success
  run grep -q 'setpriv' "$ep"
  assert_success
  run grep -q 'DEV_UID' "$ep"
  assert_success
  run grep -q 'ENTRYPOINT' "$df"
  assert_success
  # ... and the uid reaches it as env, not via `user:` (which would remove the
  # privilege the chown needs).
  run grep -q 'DEV_UID' "$compose"
  assert_success
  run grep -q 'user: "\${DEV_UID' "$compose"
  assert_failure
}

@test "Dockerfile pins the server and the bridge" {
  local df="$MODULE_DIR/Dockerfile"
  [ -f "$df" ]
  run grep -qE 'npm install -g codebase-memory-mcp@[0-9]+\.[0-9]+\.[0-9]+' "$df"
  assert_success
  # mcp-proxy 0.12.0 needs mcp<2 (the SDK moved request_ctx).
  run grep -q 'mcp-proxy==0.12.0' "$df"
  assert_success
  run grep -q '"mcp<2"' "$df"
  assert_success
  # The bridge must bind 0.0.0.0 inside the container for the host mapping.
  run grep -q -- '--host=0.0.0.0' "$df"
  assert_success
}

@test "Dockerfile passes the environment through the bridge" {
  # mcp-proxy forwards ONLY HOME and PATH unless --pass-environment is given.
  # This server needs HOME (its cache/store lives under it), so make the
  # forwarding explicit rather than relying on the proxy's incidental pass.
  run grep -q -- '--pass-environment' "${MODULE_DIR}/Dockerfile"
  assert_success
}

@test "up.sh waits for the shared gateway" {
  [ -f "${MODULE_DIR}/up.sh" ]
  [ -x "${MODULE_DIR}/up.sh" ]
  run grep -q '18504/mcp' "${MODULE_DIR}/up.sh"
  assert_success
  # ... then primes the index before the harness starts.
  run grep -q 'index-project.sh' "${MODULE_DIR}/up.sh"
  assert_success
}

# ── Repo-mount reconciliation (CODEBASE_MEMORY_ROOT drift) ────────────────────
# Docker fixes a bind mount at container creation and `devbot up` runs compose
# with --no-recreate, so a changed CODEBASE_MEMORY_ROOT must be applied by
# force-recreating the gateway. `devbot down && devbot up` is not an option:
# down is gated on the session registry and keeps the containers.

_setup_up_sandbox() {
  SANDBOX="$(mktemp -d)"
  mkdir -p "${SANDBOX}/mockbin"
  cp "${MODULE_DIR}/up.sh" "${SANDBOX}/up.sh"

  # up.sh sources functions.sh from its own dir — stub it, so the test exercises
  # the reconcile logic and not the shared library.
  cat > "${SANDBOX}/functions.sh" <<'EOF'
#!/usr/bin/env bash
_info() { true; }
_ok()   { true; }
_skip() { true; }
_warn() { echo "WARN: $*" >&2; }
# Every readiness wait is recorded, so a test can prove the retry happened, that
# it happened only once, and what arguments it was given. GATEWAY_SEQUENCE (e.g.
# "0 1") answers the calls in order and models "down, then up after the
# recreate"; without it the single GATEWAY_REACHABLE knob answers every call.
_devbot_wait_for_mcp_gateway() {
  WAIT_CALLS=$(( ${WAIT_CALLS:-0} + 1 ))
  printf '%s|' "$@" >> "${WAIT_CALLS_FILE}"
  printf '\n' >> "${WAIT_CALLS_FILE}"
  printf 'wait\n' >> "${CALL_ORDER_FILE}"
  if [[ -n "${GATEWAY_SEQUENCE:-}" ]]; then
    local answer
    answer="$(printf '%s\n' "${GATEWAY_SEQUENCE}" | cut -d' ' -f"${WAIT_CALLS}")"
    [[ "${answer:-1}" == "1" ]]
    return
  fi
  [[ "${GATEWAY_REACHABLE:-1}" == "1" ]]
}
# The derived root is exercised by src/_shared/tests/codebase_memory_root_tests.bats;
# here it only has to honour the explicit value the reconcile tests set.
_devbot_codebase_memory_root() { printf '%s\n' "${CODEBASE_MEMORY_ROOT:-${HOME}}"; }
EOF
  export WAIT_CALLS_FILE="${SANDBOX}/wait.calls"
  : > "${WAIT_CALLS_FILE}"
  # Waits and docker calls share one log, so a test can pin their order.
  export CALL_ORDER_FILE="${SANDBOX}/call.order"
  : > "${CALL_ORDER_FILE}"

  touch "${SANDBOX}/docker-compose.yml"
  export DOCKER_ARGS_FILE="${SANDBOX}/docker.args"
  : > "${DOCKER_ARGS_FILE}"

  # up.sh primes the index by calling the module's tools/index-project.sh (which
  # carries every guard and launches the index detached). Stub it and record the
  # project dir it was handed.
  mkdir -p "${SANDBOX}/tools"
  cat > "${SANDBOX}/tools/index-project.sh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${1:-}" >> "${INDEX_CALLS_FILE}"
exit 0
EOF
  chmod +x "${SANDBOX}/tools/index-project.sh"
  export INDEX_CALLS_FILE="${SANDBOX}/index.calls"
  : > "${INDEX_CALLS_FILE}"

  # Mock docker: `ps -aq` yields a container id (MOCK_CID — empty means the
  # gateway was never created); `inspect` yields the bind-mount source the test
  # asked for (MOCK_ACTUAL_MOUNT), or the container's running state (MOCK_RUNNING)
  # when the heal path asks for it. Every call is also appended to the shared
  # order log.
  cat > "${SANDBOX}/mockbin/docker" <<'EOF'
#!/usr/bin/env bash
echo "$@" >> "${DOCKER_ARGS_FILE}"
printf 'docker %s\n' "$*" >> "${CALL_ORDER_FILE}"
case "$1" in
  ps)      echo "${MOCK_CID-c0ffee}"; exit 0 ;;
  inspect)
    if [[ "$*" == *State.Running* ]]; then
      # An explicitly empty MOCK_RUNNING models a FAILED inspect: no output and a
      # nonzero exit. Unset keeps the running default.
      if [[ -n "${MOCK_RUNNING+set}" && -z "${MOCK_RUNNING}" ]]; then exit 1; fi
      echo "${MOCK_RUNNING:-true}"; exit 0
    fi
    echo "${MOCK_ACTUAL_MOUNT:-/desired}"; exit 0 ;;
esac
exit 0
EOF
  chmod +x "${SANDBOX}/mockbin/docker"
  PATH="${SANDBOX}/mockbin:${PATH}"
}

@test "up.sh force-recreates the gateway when the repo mount drifted from the desired root" {
  _setup_up_sandbox
  export MOCK_ACTUAL_MOUNT="/old/root"
  export CODEBASE_MEMORY_ROOT="/new/root"

  run bash "${SANDBOX}/up.sh"

  assert_success
  run cat "${DOCKER_ARGS_FILE}"
  assert_output --partial 'up -d --force-recreate codebase-memory-mcp'
}

@test "up.sh leaves the gateway alone when the repo mount already matches" {
  _setup_up_sandbox
  export MOCK_ACTUAL_MOUNT="/same/root"
  export CODEBASE_MEMORY_ROOT="/same/root"

  run bash "${SANDBOX}/up.sh"

  assert_success
  run cat "${DOCKER_ARGS_FILE}"
  refute_output --partial 'force-recreate'
}

# ── Healing a container that will not stay up ─────────────────────────────────
# bin/up.sh runs compose with --no-recreate, so a container whose own state went
# bad is started again rather than rebuilt: it exits 1 within seconds and nothing
# ever listens on the port. The recovery is one force-recreate, driven by the
# readiness wait — never a guess, and never on a container that is merely slow.

@test "up.sh recreates a gateway container that is not running" {
  _setup_up_sandbox
  export MOCK_ACTUAL_MOUNT="/same/root"
  export CODEBASE_MEMORY_ROOT="/same/root"
  export GATEWAY_SEQUENCE="0 1"
  export MOCK_RUNNING="false"

  run bash "${SANDBOX}/up.sh"

  assert_success
  run cat "${DOCKER_ARGS_FILE}"
  assert_output --partial 'up -d --force-recreate codebase-memory-mcp'
  # Both waits name the container — that is what makes the first one fail fast
  # instead of burning the retry budget on a URL nothing can answer.
  run grep -c '|dev-bot-codebase-memory-mcp|' "${WAIT_CALLS_FILE}"
  assert_equal "$output" "2"
  # The gateway is re-checked afterwards, and the recreate sits between the two
  # probes: wait, recreate, wait.
  run sed -n 's/^wait$/W/p; s/^docker .*force-recreate.*$/R/p' "${CALL_ORDER_FILE}"
  assert_output 'W
R
W'
}

@test "up.sh leaves a running gateway container alone when it is only slow" {
  # Up but not yet answering is a boot in progress, not a wedge: recreating it
  # would throw away a healthy start.
  _setup_up_sandbox
  export MOCK_ACTUAL_MOUNT="/same/root"
  export CODEBASE_MEMORY_ROOT="/same/root"
  export GATEWAY_REACHABLE=0
  export MOCK_RUNNING="true"

  run bash "${SANDBOX}/up.sh"

  assert_success
  run cat "${DOCKER_ARGS_FILE}"
  refute_output --partial 'force-recreate'
}

@test "up.sh does not recreate when the container state cannot be read" {
  # A failed inspect says nothing about the container. The shared helper keeps
  # retrying on a bad reading rather than reporting the gateway down; the heal
  # path has to apply the same rule before it restarts a shared gateway.
  _setup_up_sandbox
  export MOCK_ACTUAL_MOUNT="/same/root"
  export CODEBASE_MEMORY_ROOT="/same/root"
  export GATEWAY_REACHABLE=0
  export MOCK_RUNNING=""

  run bash "${SANDBOX}/up.sh"

  assert_success
  run cat "${DOCKER_ARGS_FILE}"
  refute_output --partial 'force-recreate'
}

@test "up.sh creates no container when the gateway was never created" {
  # Nothing to heal: compose deliberately excludes a disabled module, so
  # recreating here would start a service the config said not to start.
  _setup_up_sandbox
  export GATEWAY_SEQUENCE="0"
  export MOCK_CID=""

  run bash "${SANDBOX}/up.sh"

  assert_success
  run cat "${DOCKER_ARGS_FILE}"
  refute_output --partial 'force-recreate'
}

@test "up.sh names the same container the compose file declares" {
  # A drift here degrades the heal silently: the wait stops failing fast on an
  # exited container and _heal_dead_gateway finds nothing to recreate.
  local from_compose from_up
  from_compose="$(sed -n 's/^    container_name: //p' "${MODULE_DIR}/docker-compose.yml")"
  from_up="$(sed -n 's/^CONTAINER_NAME="\(.*\)"$/\1/p' "${MODULE_DIR}/up.sh")"
  [ -n "${from_compose}" ] || fail "docker-compose.yml declares no container_name"
  [ -n "${from_up}" ] || fail "up.sh declares no CONTAINER_NAME"
  assert_equal "${from_up}" "${from_compose}"
}

@test "up.sh recreates only once when the repo mount drifted and the container is down" {
  # The reconciliation already recreated the gateway. If that container is still
  # exited, healing it must report and re-check rather than recreate a shared
  # gateway a second time.
  _setup_up_sandbox
  export MOCK_ACTUAL_MOUNT="/old/root"
  export CODEBASE_MEMORY_ROOT="/new/root"
  export GATEWAY_SEQUENCE="0 1"
  export MOCK_RUNNING="false"

  run bash "${SANDBOX}/up.sh"

  assert_success
  run grep -c 'force-recreate' "${DOCKER_ARGS_FILE}"
  assert_equal "$output" "1"
  # ... and the re-check after the reconciliation's recreate still happens.
  run grep -c '|dev-bot-codebase-memory-mcp|' "${WAIT_CALLS_FILE}"
  assert_equal "$output" "2"
}

@test "up.sh recreates the gateway only once when it stays down" {
  # A recreate that changed nothing means the container's state was not the
  # problem; looping would only delay the boot.
  _setup_up_sandbox
  export MOCK_ACTUAL_MOUNT="/same/root"
  export CODEBASE_MEMORY_ROOT="/same/root"
  export GATEWAY_SEQUENCE="0 0"
  export MOCK_RUNNING="false"

  run bash "${SANDBOX}/up.sh"

  assert_success
  run grep -c 'force-recreate' "${DOCKER_ARGS_FILE}"
  assert_equal "$output" "1"
}

# ── Index priming on `devbot up` ──────────────────────────────────────────────
# The index is primed here, before the harness starts, instead of from a
# session.created hook — so it never races a gateway that is not up yet.

@test "up.sh primes the codebase index with the project directory" {
  _setup_up_sandbox
  export MOCK_ACTUAL_MOUNT="/same/root"
  export CODEBASE_MEMORY_ROOT="/same/root"
  mkdir -p "${SANDBOX}/my-project"

  run bash "${SANDBOX}/up.sh" "${SANDBOX}/my-project"

  assert_success
  run cat "${INDEX_CALLS_FILE}"
  assert_output --partial "${SANDBOX}/my-project"
}

@test "up.sh primes even when the readiness wait reports unreachable" {
  # Priming must not be gated on the curl-based readiness wait: index-project.sh
  # probes the gateway itself (bash /dev/tcp) and is the real authority.
  _setup_up_sandbox
  export MOCK_ACTUAL_MOUNT="/same/root"
  export CODEBASE_MEMORY_ROOT="/same/root"
  export GATEWAY_REACHABLE=0
  mkdir -p "${SANDBOX}/my-project"

  run bash "${SANDBOX}/up.sh" "${SANDBOX}/my-project"

  assert_success
  run cat "${INDEX_CALLS_FILE}"
  assert_output --partial "${SANDBOX}/my-project"
}

@test "no lifecycle script launches a per-instance stdio MCP process" {
  # The server runs once per machine in the shared gateway; nothing in the
  # module may exec a per-instance stdio copy of it.
  run grep -rn 'exec codebase-memory-mcp' "${MODULE_DIR}" --include='*.sh' --include='*.json'
  assert_failure
}

# ── Session-start src|app auto-index (operator directive; audit-52/54/55/56) ──

_setup_idx_sandbox() {
  SANDBOX="$(mktemp -d)"
  export DEV_BOT_ROOT="${SANDBOX}"
  mkdir -p "${SANDBOX}/src"
  # Pin codebase-memory as the active engine (real reader used by the helper).
  echo '{"codebase_index_provider": "codebase-memory"}' > "${SANDBOX}/.devbot.global.jsonc"
  export CBM_CALLS_FILE="${SANDBOX}/cbm.calls"
  : > "${CBM_CALLS_FILE}"
  # A project rooted inside the sandbox (kept outside the mocked devbot root).
  PROJ="${SANDBOX}/project"
  mkdir -p "${PROJ}"
  # Pretend the shared gateway's repo mount covers the sandbox (its real default
  # is $HOME). The scope guard skips a project outside that root.
  export CODEBASE_MEMORY_ROOT="${SANDBOX}"
  # Stub docker out: the scope guard asks the running gateway container for its
  # repo mount, and the test host may run a real one, which would make the result
  # non-hermetic. Tests then exercise the env-based fallback unless they override
  # this stub.
  mkdir -p "${SANDBOX}/stubbin"
  printf '#!/bin/bash\nexit 1\n' > "${SANDBOX}/stubbin/docker"
  chmod +x "${SANDBOX}/stubbin/docker"
  # The hook needs only python3 (its reachability guard is a bash /dev/tcp
  # connect), but this fixture still calls coreutils (mkdir/chmod/cat). A CI
  # python3 lives in a toolcache directory without them, so include the system
  # directories explicitly.
  export PATH="${SANDBOX}/stubbin:$(dirname "$(command -v python3)"):/usr/bin:/bin"

  # Stub gateway. The hook indexes through the shared gateway over MCP now, not
  # a host binary, so exercise the real streamable-http conversation: the
  # initialize handshake hands out a session id, and every tools/call is
  # recorded so the test can assert the repo_path that was asked for.
  STUB_PORT=$(( 20000 + RANDOM % 20000 ))
  cat > "${SANDBOX}/stub-gateway.py" <<'STUB'
import http.server
import json
import sys

PORT, CALLS, MODE = int(sys.argv[1]), sys.argv[2], sys.argv[3]


class Handler(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers.get("content-length", 0) or 0)
        body = json.loads(self.rfile.read(length) or b"{}")
        method = body.get("method")
        if method == "initialize":
            try:
                flag = open(MODE).read().strip()
            except OSError:
                flag = ""
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            if flag != "nosession":
                self.send_header("Mcp-Session-Id", "stub-session")
            self.end_headers()
            self.wfile.write(b'{"jsonrpc":"2.0","id":1,"result":{}}')
        elif method == "tools/call":
            # Streamable HTTP requires the id handed out by `initialize` on
            # every later request. Enforcing it here is what makes the positive
            # tests actually prove the echo — otherwise a bare call is accepted
            # and a regression that dropped the header would stay green.
            if self.headers.get("Mcp-Session-Id") != "stub-session":
                self.send_response(400)
                self.send_header("Content-Type", "application/json")
                self.end_headers()
                self.wfile.write(b'{"error":"Missing session ID"}')
                return
            with open(CALLS, "a") as fh:
                fh.write(json.dumps(body.get("params", {})) + "\n")
            try:
                flag = open(MODE).read().strip()
            except OSError:
                flag = ""
            payload = (
                b'{"jsonrpc":"2.0","id":2,"result":{"isError":true,"content":[]}}'
                if flag == "error"
                else b'{"jsonrpc":"2.0","id":2,"result":{"content":[]}}'
            )
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(payload)
        else:
            self.send_response(202)
            self.end_headers()

    def log_message(self, *args):
        pass


http.server.HTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
STUB
  : > "${SANDBOX}/stub-mode"
  python3 "${SANDBOX}/stub-gateway.py" "${STUB_PORT}" "${CBM_CALLS_FILE}" "${SANDBOX}/stub-mode" &
  STUB_PID=$!
  export CODEBASE_MEMORY_MCP_URL="http://127.0.0.1:${STUB_PORT}/mcp"

  local i
  for i in $(seq 1 50); do
    (exec 3<>"/dev/tcp/127.0.0.1/${STUB_PORT}") 2>/dev/null && return 0
    sleep 0.1
  done
  return 0
}

@test "index-project.sh: hooks.json declares the commit-triggered refresh hook" {
  # Indexing moved off session.created: `devbot up` primes it before the harness,
  # and a git commit re-primes it. The trigger is a command.after match on
  # `git commit` — not a .git/hooks script.
  run python3 -c "
import json
d = json.load(open('${MODULE_DIR}/hooks.json'))
h = d['hooks'][0]
assert h['event'] == 'command.after', h
assert h['match']['command'] == r'git\s+commit', h
assert 'index-project.sh' in h['run'][1], h
print('HOOK:OK')
"
  assert_success
  grep -qF 'HOOK:OK' <<< "$output" || fail "hooks.json shape wrong"
  [ -x "$MODULE_DIR/tools/index-project.sh" ]
}

@test "index-project.sh: indexes <project>/src through the gateway" {
  _setup_idx_sandbox
  mkdir -p "${PROJ}/src"

  run bash "$MODULE_DIR/tools/index-project.sh" "${PROJ}"
  assert_success

  local i
  for i in $(seq 1 50); do
    [[ -s "${CBM_CALLS_FILE}" ]] && break
    sleep 0.1
  done
  run cat "${CBM_CALLS_FILE}"
  assert_output --partial '"name": "index_repository"'
  assert_output --partial "${PROJ}/src"

  run cat "${PROJ}/.agents/logs/codebase-memory-index.log"
  assert_output --partial "index-project start"
  assert_output --partial "index-project finished rc=0"
}

@test "index-project.sh: falls back to <project>/app when src is absent" {
  _setup_idx_sandbox
  mkdir -p "${PROJ}/app"

  run bash "$MODULE_DIR/tools/index-project.sh" "${PROJ}"
  assert_success

  local i
  for i in $(seq 1 50); do
    [[ -s "${CBM_CALLS_FILE}" ]] && break
    sleep 0.1
  done
  run cat "${CBM_CALLS_FILE}"
  assert_output --partial '"name": "index_repository"'
  assert_output --partial "${PROJ}/app"
}

@test "index-project.sh: logs a non-zero rc when the index fails" {
  # A JSON-RPC success can still carry a failed tool result. The hook logs the
  # helper's return code, so a failed index must not read as rc=0.
  _setup_idx_sandbox
  mkdir -p "${PROJ}/src"
  echo error > "${SANDBOX}/stub-mode"

  run bash "$MODULE_DIR/tools/index-project.sh" "${PROJ}"
  assert_success

  local i
  for i in $(seq 1 50); do
    grep -q 'index-project finished' "${PROJ}/.agents/logs/codebase-memory-index.log" 2>/dev/null && break
    sleep 0.1
  done
  run cat "${PROJ}/.agents/logs/codebase-memory-index.log"
  assert_output --partial "index-project finished rc=1"
}

@test "index-project.sh: fails when the gateway never hands out a session id" {
  # The stubbed gateway enforces the session header on tools/call, so a call
  # made without one is rejected. Drives the same path a gateway that did not
  # return a session id would.
  _setup_idx_sandbox
  mkdir -p "${PROJ}/src"
  echo nosession > "${SANDBOX}/stub-mode"

  run bash "$MODULE_DIR/tools/index-project.sh" "${PROJ}"
  assert_success

  local i
  for i in $(seq 1 50); do
    grep -q 'index-project finished' "${PROJ}/.agents/logs/codebase-memory-index.log" 2>/dev/null && break
    sleep 0.1
  done
  run cat "${PROJ}/.agents/logs/codebase-memory-index.log"
  assert_output --partial "index-project finished rc=1"
  [ ! -s "${CBM_CALLS_FILE}" ]
}

@test "index-project.sh: skips silently when neither src nor app exists" {
  _setup_idx_sandbox
  run bash "$MODULE_DIR/tools/index-project.sh" "${PROJ}"
  assert_success
  [ ! -s "${CBM_CALLS_FILE}" ]
  [ ! -f "${PROJ}/.agents/logs/codebase-memory-index.log" ]
}

@test "index-project.sh: skips when opencodebase-index is the active engine" {
  _setup_idx_sandbox
  echo '{"codebase_index_provider": "opencodebase-index"}' > "${SANDBOX}/.devbot.global.jsonc"
  mkdir -p "${PROJ}/src"

  run bash "$MODULE_DIR/tools/index-project.sh" "${PROJ}"
  assert_success
  [ ! -s "${CBM_CALLS_FILE}" ]
}

@test "index-project.sh: skips with a note when the project is outside the gateway's repo root" {
  # The fixture case: the gateway's repo mount is the host's $HOME, so a
  # container-local /app is invisible to it. Priming must not log a doomed rc=1.
  _setup_idx_sandbox
  mkdir -p "${PROJ}/src"
  export CODEBASE_MEMORY_ROOT="${SANDBOX}/elsewhere"

  run bash "$MODULE_DIR/tools/index-project.sh" "${PROJ}"
  assert_success
  [ ! -s "${CBM_CALLS_FILE}" ]
  run cat "${PROJ}/.agents/logs/codebase-memory-index.log"
  assert_output --partial "index-project skipped"
  refute_output --partial "index-project start"
}

@test "index-project.sh: trusts the running gateway's mount over the env" {
  _setup_idx_sandbox
  mkdir -p "${PROJ}/src"
  # The env narrows the root to something that does NOT cover the project, but
  # the stub reports the running container's bind source as the sandbox — the
  # container wins, so the index still runs.
  export CODEBASE_MEMORY_ROOT="${SANDBOX}/narrow"
  printf '#!/bin/bash\necho "%s"\n' "${SANDBOX}" > "${SANDBOX}/stubbin/docker"
  chmod +x "${SANDBOX}/stubbin/docker"

  run bash "$MODULE_DIR/tools/index-project.sh" "${PROJ}"
  assert_success

  local i
  for i in $(seq 1 50); do
    [[ -s "${CBM_CALLS_FILE}" ]] && break
    sleep 0.1
  done
  run cat "${CBM_CALLS_FILE}"
  assert_output --partial '"name": "index_repository"'
}

@test "index-project.sh: indexes the host path when the project is a container bind mount" {
  # The e2e fixture mounts a host run dir at /app, so a container-local path is
  # invisible to the gateway even when the gateway can reach the project.
  # CODEBASE_MEMORY_HOST_PROJECT names the host path; the hook must send that
  # (same src|app subdir) instead of the container path.
  _setup_idx_sandbox
  local host_proj="${SANDBOX}/host-project"
  mkdir -p "${PROJ}/src" "${host_proj}/src"
  export CODEBASE_MEMORY_HOST_PROJECT="${host_proj}"

  run bash "$MODULE_DIR/tools/index-project.sh" "${PROJ}"
  assert_success

  local i
  for i in $(seq 1 50); do
    [[ -s "${CBM_CALLS_FILE}" ]] && break
    sleep 0.1
  done
  run cat "${CBM_CALLS_FILE}"
  assert_output --partial '"name": "index_repository"'
  assert_output --partial "${host_proj}/src"
  refute_output --partial "${PROJ}/src"
}

@test "index-project.sh: skips when the gateway is not reachable" {
  _setup_idx_sandbox
  mkdir -p "${PROJ}/src"
  # Nothing listens here. A bare harness boot without `devbot up` must be a
  # silent no-op — not a log line written on every session start.
  export CODEBASE_MEMORY_MCP_URL="http://127.0.0.1:1/mcp"

  run bash "$MODULE_DIR/tools/index-project.sh" "${PROJ}"
  assert_success
  [ ! -s "${CBM_CALLS_FILE}" ]
  [ ! -f "${PROJ}/.agents/logs/codebase-memory-index.log" ]
}
