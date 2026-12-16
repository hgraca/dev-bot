#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/mcp_env_refs_tests.bats
# Tests for the {env:VAR} presence check wired into init / reinit / harness
# start:
#
#   src/_shared/mcp_env_refs.py       — extractor: parse a canonical mcp.json
#                                       and print one `server<TAB>envkey<TAB>VAR`
#                                       line per {env:VAR} ref (whole-value in
#                                       env, possibly embedded in a header).
#   _devbot_missing_mcp_env_vars      — bash collector: scan the enabled modules
#                                       of a project, keep refs whose var is
#                                       unset/empty in the current shell env.
#   _devbot_present_missing_env_vars  — notice + prompt. Modes: ack (press any
#                                       key), gate (y/N — 1 on N), report
#                                       (notice only). DEV_BOT_DEFER_ENV_DIALOG=1,
#                                       SKIP_CONFIRM=1 and no-TTY collapse to
#                                       report (never block non-interactive).
#
# Run from project root:
#   bats src/_shared/tests/mcp_env_refs_tests.bats
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../.." && pwd)"
  EXTRACTOR="${PROJECT_ROOT}/src/_shared/mcp_env_refs.py"

  WORK="$(mktemp -d)"

  # ── Fake dev-bot root: hermetic module scan (real repo has signoz {env:}) ──
  export DEV_BOT_ROOT="${WORK}/root"
  mkdir -p "${DEV_BOT_ROOT}/src/tools" "${DEV_BOT_ROOT}/src/agentic" \
    "${DEV_BOT_ROOT}/src/harnesses"
  # Minimal global config: everything enabled.
  echo '{}' > "${DEV_BOT_ROOT}/.devbot.global.jsonc"

  # agentic/envmod — one {env:} ref + one literal + one placeholder token.
  mkdir -p "${DEV_BOT_ROOT}/src/agentic/envmod"
  cat > "${DEV_BOT_ROOT}/src/agentic/envmod/mcp.json" <<'JSON_EOF'
{
  "mcp": {
    "envmod-server": {
      "type": "stdio",
      "command": ["envmod-mcp"],
      "env": { "ENVMOD_TOKEN": "{env:ENVMOD_SECRET}", "LOG_LEVEL": "info", "HOME_DIR": "{harness-dir}/envmod" }
    }
  }
}
JSON_EOF

  # agentic/plain — no env indirection at all.
  mkdir -p "${DEV_BOT_ROOT}/src/agentic/plain"
  cat > "${DEV_BOT_ROOT}/src/agentic/plain/mcp.json" <<'JSON_EOF'
{
  "mcp": {
    "plain-server": { "type": "stdio", "command": ["plain-mcp"] }
  }
}
JSON_EOF

  # agentic/plugmod — MCP provided via opencode plugin: registration skips it,
  # so its {env:} refs must not be reported either.
  mkdir -p "${DEV_BOT_ROOT}/src/agentic/plugmod"
  echo '{}' > "${DEV_BOT_ROOT}/src/agentic/plugmod/plugin.opencode.json"
  cat > "${DEV_BOT_ROOT}/src/agentic/plugmod/mcp.json" <<'JSON_EOF'
{
  "mcp": {
    "plug-server": {
      "type": "stdio",
      "command": ["plug-mcp"],
      "env": { "PLUG_TOKEN": "{env:PLUG_SECRET}" }
    }
  }
}
JSON_EOF

  # tools/toolenv — a second module sharing the SAME env var (union/dedupe).
  mkdir -p "${DEV_BOT_ROOT}/src/tools/toolenv"
  cat > "${DEV_BOT_ROOT}/src/tools/toolenv/mcp.json" <<'JSON_EOF'
{
  "mcp": {
    "toolenv-server": {
      "type": "stdio",
      "command": ["toolenv-mcp"],
      "env": { "TOOLENV_KEY": "{env:ENVMOD_SECRET}" }
    }
  }
}
JSON_EOF

  # Project dir with a per-project config (used by the disabled-module test).
  PROJECT="${WORK}/project"
  mkdir -p "${PROJECT}"
  echo '{}' > "${PROJECT}/.devbot.project.jsonc"

  # Runtime manifest written by a module init (.opencode/<name>.mcp.json) — no
  # canonical mcp.json, indirection lives in headers. jetbrains is the real case.
  mkdir -p "${PROJECT}/.opencode"
  cat > "${PROJECT}/.opencode/jetbrains.mcp.json" <<'JSON_EOF'
{
  "jetbrains": {
    "type": "remote",
    "url": "http://127.0.0.1:64442/stream",
    "headers": { "IJ_MCP_SERVER_PROJECT_PATH": "{env:JET_DYN_SECRET}" },
    "enabled": true
  }
}
JSON_EOF

  # Source the REAL shared library (collector + presenter live there).
  source "${PROJECT_ROOT}/src/_shared/functions.sh"

  # Clean env for presence checks — ensure the fixture vars are unset.
  unset ENVMOD_SECRET PLUG_SECRET JET_DYN_SECRET 2>/dev/null || true
}

teardown() {
  unset DEV_BOT_ROOT ENVMOD_SECRET PLUG_SECRET JET_DYN_SECRET 2>/dev/null || true
  rm -rf "${WORK}" 2>/dev/null || true
}

# ── Extractor CLI (mcp_env_refs.py) ───────────────────────────────────────────

@test "extractor prints one server<TAB>envkey<TAB>VAR line per {env:VAR} ref" {
  run python3 "${EXTRACTOR}" "${DEV_BOT_ROOT}/src/agentic/envmod/mcp.json"
  assert_success
  assert_output "envmod-server	ENVMOD_TOKEN	ENVMOD_SECRET"
}

@test "extractor ignores literal values and non-env placeholder tokens" {
  run python3 "${EXTRACTOR}" "${DEV_BOT_ROOT}/src/agentic/envmod/mcp.json"
  assert_success
  refute_output --partial "LOG_LEVEL"
  refute_output --partial "harness-dir"
}

@test "extractor ignores underscore-prefixed annotation server keys" {
  cat > "${WORK}/annotated.json" <<'JSON_EOF'
{
  "mcp": {
    "_note": "annotation — must not appear",
    "real-server": { "type": "stdio", "command": ["mcp"], "env": { "K": "{env:REAL_SECRET}" } }
  }
}
JSON_EOF
  run python3 "${EXTRACTOR}" "${WORK}/annotated.json"
  assert_success
  assert_output "real-server	K	REAL_SECRET"
}

@test "extractor prints nothing for a manifest without env indirection" {
  run python3 "${EXTRACTOR}" "${DEV_BOT_ROOT}/src/agentic/plain/mcp.json"
  assert_success
  assert_output ""
}

@test "extractor fails loudly on a missing manifest" {
  run python3 "${EXTRACTOR}" "${WORK}/nope.json"
  assert_failure
}

@test "extractor reads a runtime manifest's {env:VAR} from headers" {
  cat > "${WORK}/runtime.mcp.json" <<'JSON_EOF'
{
  "jetbrains": {
    "type": "remote",
    "url": "http://127.0.0.1:64442/stream",
    "headers": { "IJ_MCP_SERVER_PROJECT_PATH": "{env:HOST_PATH}" },
    "enabled": true
  }
}
JSON_EOF
  run python3 "${EXTRACTOR}" "${WORK}/runtime.mcp.json"
  assert_success
  assert_output "jetbrains	IJ_MCP_SERVER_PROJECT_PATH	HOST_PATH"
}

# ── Bash collector (_devbot_missing_mcp_env_vars) ─────────────────────────────

@test "collector reports an unset {env:VAR} with module context" {
  run _devbot_missing_mcp_env_vars "${PROJECT}"
  assert_success
  assert_output --partial "envmod|envmod-server|ENVMOD_TOKEN|ENVMOD_SECRET"
  assert_output --partial "toolenv|toolenv-server|TOOLENV_KEY|ENVMOD_SECRET"
}

@test "collector stays silent when the env var is set" {
  export ENVMOD_SECRET="present" JET_DYN_SECRET="present"
  run _devbot_missing_mcp_env_vars "${PROJECT}"
  assert_success
  assert_output ""
}

@test "collector treats an exported-but-empty var as missing" {
  export ENVMOD_SECRET=""
  run _devbot_missing_mcp_env_vars "${PROJECT}"
  assert_success
  assert_output --partial "ENVMOD_SECRET"
}

@test "collector skips modules disabled in the project config" {
  cat > "${PROJECT}/.devbot.project.jsonc" <<'JSON_EOF'
{ "modules": { "envmod": false } }
JSON_EOF
  run _devbot_missing_mcp_env_vars "${PROJECT}"
  assert_success
  refute_output --partial "envmod"
  assert_output --partial "toolenv"
}

@test "collector skips plugin-provided modules (registration skips them)" {
  run _devbot_missing_mcp_env_vars "${PROJECT}"
  assert_success
  refute_output --partial "plugmod"
  refute_output --partial "PLUG_SECRET"
}

@test "collector reports a runtime manifest ref, labelled by manifest name" {
  run _devbot_missing_mcp_env_vars "${PROJECT}"
  assert_success
  assert_output --partial "jetbrains|jetbrains|IJ_MCP_SERVER_PROJECT_PATH|JET_DYN_SECRET"
}

@test "collector skips a runtime manifest for a disabled module" {
  cat > "${PROJECT}/.devbot.project.jsonc" <<'JSON_EOF'
{ "modules": { "jetbrains": false } }
JSON_EOF
  run _devbot_missing_mcp_env_vars "${PROJECT}"
  assert_success
  refute_output --partial "JET_DYN_SECRET"
}

# ── Notice + prompt (_devbot_present_missing_env_vars) ────────────────────────

@test "presenter notice names the var, module and the .bashrc + new-terminal hint" {
  run _devbot_present_missing_env_vars \
    "$(_devbot_missing_mcp_env_vars "${PROJECT}")" report
  assert_success
  assert_output --partial "ENVMOD_SECRET"
  assert_output --partial "envmod"
  assert_output --partial "export ENVMOD_SECRET=..."
  assert_output --partial ".bashrc"
  assert_output --regexp "[Nn][Ee][Ww] terminal"
}

@test "presenter ack mode collapses to report under SKIP_CONFIRM (no prompt, exit 0)" {
  SKIP_CONFIRM=1 run _devbot_present_missing_env_vars \
    "$(_devbot_missing_mcp_env_vars "${PROJECT}")" ack
  assert_success
  assert_output --partial "ENVMOD_SECRET"
  refute_output --partial "Press any key"
}

@test "presenter gate mode collapses to report under SKIP_CONFIRM (launch anyway)" {
  SKIP_CONFIRM=1 run _devbot_present_missing_env_vars \
    "$(_devbot_missing_mcp_env_vars "${PROJECT}")" gate
  assert_success
  assert_output --partial "ENVMOD_SECRET"
  refute_output --partial "Launch the harness anyway"
}

@test "presenter stays silent when there is nothing missing" {
  run _devbot_present_missing_env_vars "" report
  assert_success
  assert_output ""
}

@test "presenter defer mode emits a compact notice, not the full guidance" {
  DEV_BOT_DEFER_ENV_DIALOG=1 run _devbot_present_missing_env_vars \
    "$(_devbot_missing_mcp_env_vars "${PROJECT}")" ack
  assert_success
  assert_output --partial "unset env var(s)"
  assert_output --partial "ENVMOD_SECRET"
  assert_output --partial "full notice at end of init"
  refute_output --partial ".bashrc"
  refute_output --partial "Press any key"
}

@test "check wrapper returns 0 silently when no refs are missing" {
  export ENVMOD_SECRET="present" JET_DYN_SECRET="present"
  run _devbot_check_mcp_env_vars "${PROJECT}" ack
  assert_success
  assert_output ""
}

# ── Embedded {env:VAR} in headers ─────────────────────────────────────────────

@test "extractor reads an EMBEDDED {env:VAR} from a canonical manifest's headers" {
  # Headers relax the whole-value rule: the upstream scheme prefix lives on the
  # same value ("Sentry-Bearer <token>"), unlike env values which stay
  # whole-value-only.
  cat > "${WORK}/canonical-headers.json" <<'JSON_EOF'
{
  "mcp": {
    "sentry": {
      "type": "http",
      "url": "https://mcp.sentry.dev/mcp",
      "headers": { "Authorization": "Sentry-Bearer {env:SENTRY_ACCESS_TOKEN}" }
    }
  }
}
JSON_EOF
  run python3 "${EXTRACTOR}" "${WORK}/canonical-headers.json"
  assert_success
  assert_output "sentry	Authorization	SENTRY_ACCESS_TOKEN"
}

@test "extractor reads an EMBEDDED {env:VAR} from a runtime manifest's headers" {
  cat > "${WORK}/runtime-embedded.mcp.json" <<'JSON_EOF'
{
  "jetbrains": {
    "type": "remote",
    "url": "http://127.0.0.1:1/stream",
    "headers": { "Authorization": "Bearer {env:RUNTIME_EMBEDDED_SECRET}" },
    "enabled": true
  }
}
JSON_EOF
  run python3 "${EXTRACTOR}" "${WORK}/runtime-embedded.mcp.json"
  assert_success
  assert_output "jetbrains	Authorization	RUNTIME_EMBEDDED_SECRET"
}

@test "collector reports an unset header token of an enabled canonical module" {
  mkdir -p "${DEV_BOT_ROOT}/src/agentic/headermod"
  cat > "${DEV_BOT_ROOT}/src/agentic/headermod/mcp.json" <<'JSON_EOF'
{
  "mcp": {
    "headermod-server": {
      "type": "http",
      "url": "https://example.com/mcp",
      "headers": { "Authorization": "Bearer {env:HEADERMOD_SECRET}" }
    }
  }
}
JSON_EOF
  unset HEADERMOD_SECRET 2>/dev/null || true
  run _devbot_missing_mcp_env_vars "${PROJECT}"
  assert_success
  assert_output --partial "headermod|headermod-server|Authorization|HEADERMOD_SECRET"
}

@test "a disabled canonical server's {env:VAR} is not a required env var" {
  # A server that ships wired-but-off is never launched by default, so its token
  # must not make enabling the module alone prompt for a credential no session
  # asks for. The check applies again once the server is switched on.
  local manifest="${BATS_TEST_TMPDIR}/disabled-refs/mcp.json"
  mkdir -p "$(dirname "${manifest}")"
  cat >"${manifest}" <<'JSON'
{
  "mcp": {
    "off": { "type": "http", "enabled": false, "url": "https://off.example/mcp",
             "headers": { "X-API-KEY": "{env:OFF_TOKEN}" } },
    "on":  { "type": "http", "url": "https://on.example/mcp",
             "headers": { "X-API-KEY": "{env:ON_TOKEN}" } }
  }
}
JSON

  run python3 "${PROJECT_ROOT}/src/_shared/mcp_env_refs.py" "${manifest}"
  assert_success
  assert_output --partial "ON_TOKEN"
  refute_output --partial "OFF_TOKEN"
}

@test "a server the project config switched ON requires its token" {
  # The manifest's `enabled: false` is only the shipped default. The config owns
  # the switch, so a user who turned the server on must be asked for the key.
  local dir="${BATS_TEST_TMPDIR}/enabled-by-config"
  mkdir -p "${dir}"
  cat >"${dir}/mcp.json" <<'JSON'
{
  "mcp": {
    "on": { "type": "http", "enabled": false, "url": "https://on.example/mcp",
            "headers": { "X-API-KEY": "{env:ON_TOKEN}" } }
  }
}
JSON
  printf '%s\n' '{"mcp":{"servers":{"on":{"disabled":false}}}}' >"${dir}/opencode.jsonc"

  run python3 "${PROJECT_ROOT}/src/_shared/mcp_env_refs.py" "${dir}/mcp.json" \
    --project "${dir}"
  assert_success
  assert_output --partial "ON_TOKEN"
}

@test "a server the project config switched OFF does not require its token" {
  local dir="${BATS_TEST_TMPDIR}/disabled-by-config"
  mkdir -p "${dir}"
  cat >"${dir}/mcp.json" <<'JSON'
{
  "mcp": {
    "off": { "type": "http", "url": "https://off.example/mcp",
             "headers": { "X-API-KEY": "{env:OFF_TOKEN}" } }
  }
}
JSON
  printf '%s\n' '{"mcp":{"servers":{"off":{"disabled":true}}}}' >"${dir}/opencode.jsonc"

  run python3 "${PROJECT_ROOT}/src/_shared/mcp_env_refs.py" "${dir}/mcp.json" \
    --project "${dir}"
  assert_success
  refute_output --partial "OFF_TOKEN"
}

@test "enabled_when_untoggled requires the token on the untoggled harness" {
  local dir="${BATS_TEST_TMPDIR}/untoggled"
  mkdir -p "${dir}"
  cat >"${dir}/mcp.json" <<'JSON'
{
  "mcp": {
    "s": { "type": "stdio", "command": ["s-mcp"], "enabled": false,
           "enabled_when_untoggled": ["claudecode"],
           "env": { "S_TOKEN": "{env:S_TOKEN}" } }
  }
}
JSON

  run python3 "${PROJECT_ROOT}/src/_shared/mcp_env_refs.py" "${dir}/mcp.json" \
    --harness claudecode
  assert_success
  assert_output --partial "S_TOKEN"

  run python3 "${PROJECT_ROOT}/src/_shared/mcp_env_refs.py" "${dir}/mcp.json" \
    --harness opencode-v2
  assert_success
  refute_output --partial "S_TOKEN"
}

@test "the selected harness decides which config carries the switch" {
  # A harness switch leaves the old config behind: both files exist, and only the
  # live one may answer. Reading the stale one would either prompt for a token
  # nobody needs or hide one that is required.
  local dir="${BATS_TEST_TMPDIR}/harness-choice"
  mkdir -p "${dir}"
  cat >"${dir}/mcp.json" <<'JSON'
{
  "mcp": {
    "s": { "type": "http", "url": "https://s.example/mcp",
           "headers": { "X-API-KEY": "{env:S_TOKEN}" } }
  }
}
JSON
  # Stale claude config: the server is absent there.
  printf '%s\n' '{"mcpServers":{}}' >"${dir}/.mcp.json"
  # Live opencode config: the server is wired and enabled.
  printf '%s\n' '{"mcp":{"servers":{"s":{"disabled":false}}}}' >"${dir}/opencode.jsonc"

  run python3 "${PROJECT_ROOT}/src/_shared/mcp_env_refs.py" "${dir}/mcp.json" \
    --project "${dir}" --harness opencode-v2
  assert_success
  assert_output --partial "S_TOKEN"

  run python3 "${PROJECT_ROOT}/src/_shared/mcp_env_refs.py" "${dir}/mcp.json" \
    --project "${dir}" --harness claudecode
  assert_success
  refute_output --partial "S_TOKEN"
}
