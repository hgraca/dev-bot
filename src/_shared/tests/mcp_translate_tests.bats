#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/mcp_translate_tests.bats
# Tests for mcp_translate.py — the single canonical→harness translator that
# both harness adapters (bin/init.sh opencode registration, claudecode
# _wire_mcp) and mcp_key_is_current.py consume.
#
# Canonical module manifest (src/agentic/<module>/mcp.json):
#   { "mcp": { "<server>": { "type": "stdio"|"http",
#                            "command": [argv...],   // stdio
#                            "url": "...",           // http
#                            "oauth": bool,          // http passthrough
#                            "enabled": bool,        // per-server on/off — opencode
#                                                    // only; claudecode drops it
#                            "headers": { "K": "V" },// http only; {env:VAR} may be
#                                                    // embedded ("Bearer {env:T}")
#                            "env": { "K": "V" } } } }
#
# Tokens resolved at translation: {harness-dir} → .opencode/.claude,
# {host} → opencode/claude; placeholders __GPU_ENABLED__ and __DEV_BOT_ROOT__
# resolved only when --gpu/--root are given (mcp_key_is_current leaves them
# literal and applies its own placeholder-insensitive comparison).
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../.." && pwd)"
  TOOL="${PROJECT_ROOT}/src/_shared/mcp_translate.py"

  WORK="$(mktemp -d)"

  # stdio server launched through a bash wrapper with a harness-dir token.
  cat > "$WORK/stdio.json" <<'JSON_EOF'
{
  "mcp": {
    "graphify": {
      "type": "stdio",
      "command": ["bash", "-c", "exec bash {harness-dir}/graphify-serve.sh graphify-out/graph.json"],
      "env": { "LOG_LEVEL": "info" }
    }
  }
}
JSON_EOF

  # http server (context7-style remote).
  cat > "$WORK/http.json" <<'JSON_EOF'
{
  "mcp": {
    "context7": {
      "type": "http",
      "url": "https://mcp.context7.com/mcp",
      "oauth": false
    }
  }
}
JSON_EOF

  # Direct-binary stdio server (no wrapper) — claudecode gets no args key.
  cat > "$WORK/direct.json" <<'JSON_EOF'
{
  "mcp": {
    "codebase-memory": { "type": "stdio", "command": ["codebase-memory-mcp"] }
  }
}
JSON_EOF

  # Host token (opencodebase-index --host) + a GPU placeholder in env.
  cat > "$WORK/tokens.json" <<'JSON_EOF'
{
  "mcp": {
    "opencodebase-index": {
      "type": "stdio",
      "command": ["bash", "-c", "exec node {harness-dir}/opencodebase-index-mcp-wrapper.js npx opencode-codebase-index-mcp --project . --host {host}"],
      "env": { "QMD_LLAMA_GPU": "__GPU_ENABLED__", "MDCTX_ROOT": "__DEV_BOT_ROOT__/storage/global-memories" }
    }
  }
}
JSON_EOF

  # Underscore-prefixed keys are annotations and must be ignored.
  cat > "$WORK/annotated.json" <<'JSON_EOF'
{
  "mcp": {
    "_note": "this must not appear in output",
    "qmd": { "type": "stdio", "command": ["qmd", "mcp"] }
  }
}
JSON_EOF

  # Canonical JSON (single-line) for jq -S comparison.
  cat > "$WORK/invalid-type.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": { "type": "remote", "url": "https://example.com/mcp" }
  }
}
JSON_EOF

  cat > "$WORK/missing-command.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": { "type": "stdio" }
  }
}
JSON_EOF

  # Leftover harness-shaped fields must fail loudly, not silently drop.
  cat > "$WORK/http-with-command.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": { "type": "http", "url": "https://example.com/mcp", "command": ["npx", "mcp-server"] }
  }
}
JSON_EOF

  cat > "$WORK/stdio-with-oauth.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": { "type": "stdio", "command": ["qmd", "mcp"], "oauth": false }
  }
}
JSON_EOF

  # {env:VAR} indirection is whole-value-only and must be well-formed.
  cat > "$WORK/env-embedded.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": { "type": "stdio", "command": ["qmd", "mcp"], "env": { "HOST": "https://{env:API_HOST}/v1" } }
  }
}
JSON_EOF

  cat > "$WORK/env-malformed.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": { "type": "stdio", "command": ["qmd", "mcp"], "env": { "KEY": "{env:UNCLOSED" } }
  }
}
JSON_EOF

  # Env indirection maps per harness: opencode keeps {env:VAR} (native), the
  # claudecode target config uses ${VAR} (native Claude Code expansion).
  cat > "$WORK/env-indirect.json" <<'JSON_EOF'
{
  "mcp": {
    "signoz": {
      "type": "stdio",
      "command": ["signoz-mcp-server"],
      "env": { "SIGNOZ_URL": "https://signoz.get-e.com", "SIGNOZ_API_KEY": "{env:SIGNOZ_AUTH_TOKEN}" }
    }
  }
}
JSON_EOF

  # Per-server enablement: a module can ship its server wired but not started.
  cat > "$WORK/enabled-false.json" <<'JSON_EOF'
{
  "mcp": {
    "chrome-devtools": {
      "type": "stdio",
      "command": ["bash", "-c", "exec bash {harness-dir}/chrome-devtools-serve.mcp.sh"],
      "enabled": false
    }
  }
}
JSON_EOF

  cat > "$WORK/enabled-true.json" <<'JSON_EOF'
{
  "mcp": {
    "signoz": {
      "type": "http",
      "url": "http://127.0.0.1:18502/mcp",
      "enabled": true
    }
  }
}
JSON_EOF

  cat > "$WORK/enabled-nonbool.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": { "type": "stdio", "command": ["qmd", "mcp"], "enabled": "no" }
  }
}
JSON_EOF

  cat > "$WORK/enabled-untoggled.json" <<'JSON_EOF'
{
  "mcp": {
    "sonarqube": {
      "type": "stdio",
      "command": ["bash", "-c", "exec bash {harness-dir}/sonarqube-serve.mcp.sh"],
      "enabled": false,
      "enabled_when_untoggled": ["claudecode"]
    }
  }
}
JSON_EOF

  cat > "$WORK/enabled-untoggled-bad.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": {
      "type": "stdio",
      "command": ["qmd", "mcp"],
      "enabled": false,
      "enabled_when_untoggled": ["vscode"]
    }
  }
}
JSON_EOF

  # Per-server timeout: a slow-starting server needs longer than opencode's
  # 30 s default before `initialize` answers.
  cat > "$WORK/timeout.json" <<'JSON_EOF'
{
  "mcp": {
    "sonarqube": {
      "type": "stdio",
      "command": ["bash", "-c", "exec bash {harness-dir}/sonarqube-serve.mcp.sh"],
      "enabled": false,
      "timeout": 120000
    }
  }
}
JSON_EOF

  cat > "$WORK/timeout-nonint.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": { "type": "stdio", "command": ["qmd", "mcp"], "timeout": "90000" }
  }
}
JSON_EOF

  cat > "$WORK/timeout-nonpositive.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": { "type": "stdio", "command": ["qmd", "mcp"], "timeout": 0 }
  }
}
JSON_EOF

  cat > "$WORK/timeout-bool.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": { "type": "stdio", "command": ["qmd", "mcp"], "timeout": true }
  }
}
JSON_EOF

  # http headers carrying a token. {env:VAR} may be EMBEDDED here (unlike env
  # values, where it stays whole-value-only): the upstream API needs a scheme
  # prefix on the same value ("Sentry-Bearer <token>").
  cat > "$WORK/http-headers.json" <<'JSON_EOF'
{
  "mcp": {
    "sentry": {
      "type": "http",
      "url": "https://mcp.sentry.dev/mcp",
      "oauth": false,
      "enabled": false,
      "headers": { "Authorization": "Sentry-Bearer {env:SENTRY_ACCESS_TOKEN}" }
    }
  }
}
JSON_EOF

  cat > "$WORK/stdio-with-headers.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": { "type": "stdio", "command": ["qmd", "mcp"], "headers": { "X-Trace": "on" } }
  }
}
JSON_EOF

  cat > "$WORK/headers-malformed.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": {
      "type": "http",
      "url": "https://example.com/mcp",
      "headers": { "Authorization": "Bearer {env:UNCLOSED" }
    }
  }
}
JSON_EOF

  cat > "$WORK/headers-nonstring.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": {
      "type": "http",
      "url": "https://example.com/mcp",
      "headers": { "X-Count": 3 }
    }
  }
}
JSON_EOF

  # A present-but-null headers map: both emitters key off presence, so this must
  # be rejected rather than written into a harness config as `headers: null`.
  cat > "$WORK/headers-null.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": {
      "type": "http",
      "url": "https://example.com/mcp",
      "headers": null
    }
  }
}
JSON_EOF

  # The canonical spelling is {env:VAR}; a ${VAR} here would stay literal on
  # opencode while Claude Code expanded it — the divergence the rule prevents.
  cat > "$WORK/headers-dollar-native.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": {
      "type": "http",
      "url": "https://example.com/mcp",
      "headers": { "Authorization": "Bearer ${SENTRY_TOKEN}" }
    }
  }
}
JSON_EOF
}

teardown() {
  rm -rf "$WORK" 2>/dev/null || true
}

assert_json_eq() {
  # Compare two JSON blobs key-order-insensitively.
  assert_equal "$(jq -S . <<<"$1")" "$(jq -S . <<<"$2")"
}

@test "stdio entry translates to opencode local shape with environment" {
  run python3 "$TOOL" "$WORK/stdio.json" opencode
  assert_success
  assert_json_eq "$output" '{"graphify": {"type": "local", "command": ["bash", "-c", "exec bash .opencode/graphify-serve.sh graphify-out/graph.json"], "environment": {"LOG_LEVEL": "info"}}}'
}

@test "stdio entry translates to claudecode stdio shape with command+args and env" {
  run python3 "$TOOL" "$WORK/stdio.json" claudecode
  assert_success
  assert_json_eq "$output" '{"graphify": {"type": "stdio", "command": "bash", "args": ["-c", "exec bash .claude/graphify-serve.sh graphify-out/graph.json"], "env": {"LOG_LEVEL": "info"}}}'
}

@test "http entry translates to opencode remote (oauth kept)" {
  run python3 "$TOOL" "$WORK/http.json" opencode
  assert_success
  assert_json_eq "$output" '{"context7": {"type": "remote", "url": "https://mcp.context7.com/mcp", "oauth": false}}'
}

@test "http entry translates to claudecode http (oauth dropped)" {
  run python3 "$TOOL" "$WORK/http.json" claudecode
  assert_success
  assert_json_eq "$output" '{"context7": {"type": "http", "url": "https://mcp.context7.com/mcp"}}'
}

@test "direct-binary stdio entry gets no args key on claudecode" {
  run python3 "$TOOL" "$WORK/direct.json" claudecode
  assert_success
  assert_json_eq "$output" '{"codebase-memory": {"type": "stdio", "command": "codebase-memory-mcp"}}'
}

@test "{harness-dir} and {host} tokens resolve per harness" {
  # {host} is the PRODUCT name: opencode, and "claude" for claudecode (its
  # module/dir name is claudecode/.claude — assert an exact boundary so a
  # "claudecode" resolution cannot false-pass on the "claude" substring).
  run python3 "$TOOL" "$WORK/tokens.json" claudecode
  assert_success
  assert_output --partial "exec node .claude/opencodebase-index-mcp-wrapper.js"
  assert_output --regexp -- '--host claude[" ]'
  refute_output --partial 'claudecode'

  run python3 "$TOOL" "$WORK/tokens.json" opencode
  assert_success
  assert_output --partial "exec node .opencode/opencodebase-index-mcp-wrapper.js"
  assert_output --regexp -- '--host opencode[" ]'
}

@test "placeholders resolved when --gpu/--root given, left literal otherwise" {
  run python3 "$TOOL" "$WORK/tokens.json" opencode --gpu cuda --root /opt/dev-bot
  assert_success
  assert_output --partial '"QMD_LLAMA_GPU": "cuda"'
  assert_output --partial '"MDCTX_ROOT": "/opt/dev-bot/storage/global-memories"'

  run python3 "$TOOL" "$WORK/tokens.json" opencode
  assert_success
  assert_output --partial '"QMD_LLAMA_GPU": "__GPU_ENABLED__"'
  assert_output --partial '"MDCTX_ROOT": "__DEV_BOT_ROOT__/storage/global-memories"'
}

@test "underscore-prefixed server keys are ignored" {
  run python3 "$TOOL" "$WORK/annotated.json" opencode
  assert_success
  assert_json_eq "$output" '{"qmd": {"type": "local", "command": ["qmd", "mcp"]}}'
}

@test "unknown transport type fails loudly" {
  run python3 "$TOOL" "$WORK/invalid-type.json" opencode
  assert_failure
  assert_output --partial "unsupported transport type 'remote'"
}

@test "stdio entry without command fails loudly" {
  run python3 "$TOOL" "$WORK/missing-command.json" opencode
  assert_failure
  assert_output --partial "command"
}

@test "http entry with a command fails loudly" {
  run python3 "$TOOL" "$WORK/http-with-command.json" opencode
  assert_failure
  assert_output --partial "command"
}

@test "stdio entry with oauth fails loudly" {
  run python3 "$TOOL" "$WORK/stdio-with-oauth.json" opencode
  assert_failure
  assert_output --partial "oauth"
}

@test "embedded {env:VAR} in an env value fails loudly (whole-value-only)" {
  run python3 "$TOOL" "$WORK/env-embedded.json" opencode
  assert_failure
  assert_output --partial "whole value"
}

@test "a ${VAR} in an env value fails loudly (canonical spelling is {env:VAR})" {
  # Opencode keeps ${VAR} literal while Claude Code expands it, so the two
  # harnesses would disagree about the same canonical manifest.
  cat > "$WORK/env-shell-var.json" <<'JSON_EOF'
{
  "mcp": {
    "bad": { "type": "stdio", "command": ["qmd", "mcp"], "env": { "KEY": "${API_KEY}" } }
  }
}
JSON_EOF
  run python3 "$TOOL" "$WORK/env-shell-var.json" opencode
  assert_failure
  assert_output --partial "spells env indirection"
}

@test "malformed {env:VAR} token fails loudly" {
  run python3 "$TOOL" "$WORK/env-malformed.json" opencode
  assert_failure
  assert_output --partial "{env:"
}

@test "{env:VAR} maps to native syntax per harness (opencode {env:}, claudecode \${})" {
  # opencode keeps {env:VAR} — it interpolates natively at launch. claudecode
  # must not see the token resolved to a plaintext secret at registration; the
  # target .mcp.json uses Claude Code's own ${VAR} expansion instead.
  run python3 "$TOOL" "$WORK/env-indirect.json" opencode
  assert_success
  assert_output --partial '"SIGNOZ_API_KEY": "{env:SIGNOZ_AUTH_TOKEN}"'

  # Set the variable: a translator that resolves the reference would emit this
  # value instead of the token, and the assertion must catch it.
  export SIGNOZ_AUTH_TOKEN="devbot-test-secret-env"
  run python3 "$TOOL" "$WORK/env-indirect.json" claudecode
  assert_success
  assert_output --partial '"SIGNOZ_API_KEY": "${SIGNOZ_AUTH_TOKEN}"'
  refute_output --partial "devbot-test-secret-env"
}

@test "enabled: false is emitted for opencode (wired, not started)" {
  run python3 "$TOOL" "$WORK/enabled-false.json" opencode
  assert_success
  assert_json_eq "$output" '{"chrome-devtools": {"type": "local", "command": ["bash", "-c", "exec bash .opencode/chrome-devtools-serve.mcp.sh"], "enabled": false}}'
}

@test "translator: claudecode output drops enabled (translator-level)" {
  # Translator-only: it never emits `enabled` for claudecode (Claude Code has no
  # per-server on/off in .mcp.json, so writing the key would claim a state the
  # client ignores). The HARNESS wiring additionally OMITS an `enabled: false`
  # server from .mcp.json entirely — that end state is asserted in
  # dynamic_mcp_tests.bats, not here.
  run python3 "$TOOL" "$WORK/enabled-false.json" claudecode
  assert_success
  refute_output --partial "enabled"
  assert_json_eq "$output" '{"chrome-devtools": {"type": "stdio", "command": "bash", "args": ["-c", "exec bash .claude/chrome-devtools-serve.mcp.sh"]}}'
}

@test "enabled: true passes through unchanged for opencode (http)" {
  run python3 "$TOOL" "$WORK/enabled-true.json" opencode
  assert_success
  assert_json_eq "$output" '{"signoz": {"type": "remote", "url": "http://127.0.0.1:18502/mcp", "enabled": true}}'
}

@test "enabled_when_untoggled keeps opencode off but wires claudecode on" {
  run python3 "$TOOL" "$WORK/enabled-untoggled.json" opencode
  assert_success
  assert_output --partial '"enabled": false'

  run python3 -c "
import sys
sys.path.insert(0, '${PROJECT_ROOT}/src/_shared')
from mcp_translate import enabled_for, load_canonical, server_map
entry = server_map(load_canonical('$WORK/enabled-untoggled.json'))['sonarqube']
assert enabled_for(entry, 'claudecode') is True
assert enabled_for(entry, 'opencode') is False
assert enabled_for(entry, 'opencode-v2') is False
print('UNTOGGLED:OK')
"
  assert_success
  grep -qF 'UNTOGGLED:OK' <<< "$output" || fail "enabled_when_untoggled predicate wrong"
}

@test "enabled_when_untoggled: an unknown harness name is rejected" {
  run python3 "$TOOL" "$WORK/enabled-untoggled-bad.json" opencode
  assert_failure
  assert_output --partial 'enabled_when_untoggled'
}

@test "a non-boolean enabled fails loudly" {
  run python3 "$TOOL" "$WORK/enabled-nonbool.json" opencode
  assert_failure
  assert_output --partial "boolean"
}

@test "timeout is emitted for opencode alongside enabled" {
  run python3 "$TOOL" "$WORK/timeout.json" opencode
  assert_success
  assert_json_eq "$output" '{"sonarqube": {"type": "local", "command": ["bash", "-c", "exec bash .opencode/sonarqube-serve.mcp.sh"], "enabled": false, "timeout": 120000}}'
}

@test "translator: claudecode output drops timeout (translator-level)" {
  # Claude Code's .mcp.json has no per-connection timeout field — it is set
  # with the MCP_TIMEOUT environment variable — so the key is not emitted.
  run python3 "$TOOL" "$WORK/timeout.json" claudecode
  assert_success
  refute_output --partial "timeout"
  assert_json_eq "$output" '{"sonarqube": {"type": "stdio", "command": "bash", "args": ["-c", "exec bash .claude/sonarqube-serve.mcp.sh"]}}'
}

@test "a non-integer timeout fails loudly" {
  run python3 "$TOOL" "$WORK/timeout-nonint.json" opencode
  assert_failure
  assert_output --partial "positive integer"
}

@test "a non-positive timeout fails loudly" {
  run python3 "$TOOL" "$WORK/timeout-nonpositive.json" opencode
  assert_failure
  assert_output --partial "positive integer"
}

@test "a boolean timeout fails loudly (bools are not ints)" {
  run python3 "$TOOL" "$WORK/timeout-bool.json" opencode
  assert_failure
  assert_output --partial "positive integer"
}

@test "unsupported harness fails loudly" {
  run python3 "$TOOL" "$WORK/stdio.json" netbeans
  assert_failure
}

@test "http headers pass to opencode remote with embedded {env:VAR} intact" {
  # opencode interpolates {env:VAR} natively at launch, embedded included.
  run python3 "$TOOL" "$WORK/http-headers.json" opencode
  assert_success
  assert_json_eq "$output" '{"sentry": {"type": "remote", "url": "https://mcp.sentry.dev/mcp", "oauth": false, "enabled": false, "headers": {"Authorization": "Sentry-Bearer {env:SENTRY_ACCESS_TOKEN}"}}}'
}

@test "http headers map to claudecode with embedded \${VAR} (oauth/enabled dropped)" {
  # Claude Code expands ${VAR} inside headers — the token is never resolved to
  # plaintext at registration. The variable is set so a resolver would leak it.
  export SENTRY_ACCESS_TOKEN="devbot-test-secret-header"
  run python3 "$TOOL" "$WORK/http-headers.json" claudecode
  assert_success
  assert_json_eq "$output" '{"sentry": {"type": "http", "url": "https://mcp.sentry.dev/mcp", "headers": {"Authorization": "Sentry-Bearer ${SENTRY_ACCESS_TOKEN}"}}}'
  refute_output --partial "devbot-test-secret-header"
}

@test "stdio entry with headers fails loudly (http-only)" {
  run python3 "$TOOL" "$WORK/stdio-with-headers.json" opencode
  assert_failure
  assert_output --partial "headers"
}

@test "malformed {env:VAR} in a header fails loudly" {
  run python3 "$TOOL" "$WORK/headers-malformed.json" opencode
  assert_failure
  assert_output --partial "{env:"
}

@test "non-string header value fails loudly" {
  run python3 "$TOOL" "$WORK/headers-nonstring.json" opencode
  assert_failure
  assert_output --partial "headers"
}

@test "headers: null fails loudly (present-but-invalid, not absent)" {
  # Regression: `is not None` used to accept a null map, which the claudecode
  # emitter then crashed on and the opencode one wrote through verbatim.
  run python3 "$TOOL" "$WORK/headers-null.json" claudecode
  assert_failure
  assert_output --partial "headers"
  refute_output --partial "Traceback"
}

@test "a canonical header written as \${VAR} fails loudly (wrong spelling)" {
  run python3 "$TOOL" "$WORK/headers-dollar-native.json" opencode
  assert_failure
  assert_output --partial "env:VAR"
}

@test "opencode-v2 translates to the opencode shape" {
  # 2.x shares the 1.x config shape and directory; only the plugin API differs.
  run python3 "${TOOL}" "${PROJECT_ROOT}/src/agentic/tools-mcp/mcp.json" opencode
  assert_success
  local v1="${output}"
  run python3 "${TOOL}" "${PROJECT_ROOT}/src/agentic/tools-mcp/mcp.json" opencode-v2
  assert_success
  assert_equal "${output}" "${v1}"
  assert_output --partial '.opencode/tools-mcp-serve.sh'
}

# ── --batch: one launch for a set of manifests ────────────────────────────────
# The v2 harness wires every enabled module's manifest at init. One process per
# manifest dominated that step, so the batch mode replaced it; these pin the
# contract the harness parses.

@test "--batch emits one record per manifest, keyed by module" {
  run python3 "${TOOL}" --batch --harness opencode \
    "${PROJECT_ROOT}/src/agentic/tools-mcp/mcp.json" \
    "${PROJECT_ROOT}/src/agentic/mdctx/mcp.json"
  assert_success

  local records="${output}"
  run python3 - "${records}" <<'PY'
import json, sys
lines = [l for l in sys.argv[1].splitlines() if l.strip()]
assert len(lines) == 2, lines
records = [json.loads(l) for l in lines]
assert {r["module"] for r in records} == {"tools-mcp", "mdctx"}, records
assert all(r.get("servers") for r in records), records
PY
  assert_success
}

@test "--batch keeps translating the rest when one manifest is unusable" {
  local broken="${BATS_TEST_TMPDIR}/broken/mcp.json"
  mkdir -p "$(dirname "${broken}")"
  printf '{ "mcp": { "x": { "type": "nonsense" } } }\n' >"${broken}"

  run python3 "${TOOL}" --batch --harness opencode "${broken}" \
    "${PROJECT_ROOT}/src/agentic/tools-mcp/mcp.json"
  assert_success

  local records="${output}"
  run python3 - "${records}" <<'PY'
import json, sys
lines = [l for l in sys.argv[1].splitlines() if l.strip()]
records = [json.loads(l) for l in lines]
assert len(records) == 2, records
# The unusable one is an error record; the good one still carries its servers.
assert any("error" in r for r in records), records
assert any(r.get("servers") for r in records), records
PY
  assert_success
}

@test "single-manifest mode still takes the harness as its last argument" {
  run python3 "${TOOL}" "${PROJECT_ROOT}/src/agentic/tools-mcp/mcp.json" opencode
  assert_success
  assert_output --partial '"devbot-tools"'
}

@test "--batch survives a manifest that is not an object at all" {
  # A list, string or null at the top level used to raise before the per-manifest
  # error handling, which discarded every later manifest's record too.
  local list="${BATS_TEST_TMPDIR}/listy/mcp.json"
  mkdir -p "$(dirname "${list}")"
  printf '["not", "a", "manifest"]\n' >"${list}"

  run python3 "${TOOL}" --batch --harness opencode "${list}" \
    "${PROJECT_ROOT}/src/agentic/tools-mcp/mcp.json"
  assert_success

  local records="${output}"
  run python3 - "${records}" <<'PY2'
import json, sys
records = [json.loads(l) for l in sys.argv[1].splitlines() if l.strip()]
assert len(records) == 2, records
assert any("error" in r for r in records), records
assert any(r.get("servers") for r in records), records
PY2
  assert_success
}

# ── Module-declared variables ({var:NAME} + root `_vars`) ────────────────────

@test "{var:NAME} resolves to the declared default" {
  local manifest="${BATS_TEST_TMPDIR}/vars/mcp.json"
  mkdir -p "$(dirname "${manifest}")"
  cat >"${manifest}" <<'JSON'
{
  "_vars": { "EP": { "config": "some_endpoint", "default": "https://default.example/mcp" } },
  "mcp": { "s": { "type": "http", "url": "{var:EP}" } }
}
JSON

  run python3 "${TOOL}" "${manifest}" opencode
  assert_success
  assert_output --partial '"url": "https://default.example/mcp"'
}

@test "{var:NAME} takes the project config value over the declared default" {
  local dir="${BATS_TEST_TMPDIR}/vars-override"
  mkdir -p "${dir}/proj"
  cat >"${dir}/mcp.json" <<'JSON'
{
  "_vars": { "EP": { "config": "some_endpoint", "default": "https://default.example/mcp" } },
  "mcp": { "s": { "type": "http", "url": "{var:EP}" } }
}
JSON
  printf '{ "some_endpoint": "https://override.example/mcp" }\n' \
    >"${dir}/proj/.devbot.project.jsonc"

  run python3 "${TOOL}" "${dir}/mcp.json" opencode \
    --project "${dir}/proj" --global-config /dev/null
  assert_success
  assert_output --partial '"url": "https://override.example/mcp"'
}

@test "{var:NAME} takes the global config value when the project states none" {
  local dir="${BATS_TEST_TMPDIR}/vars-global"
  mkdir -p "${dir}/proj"
  cat >"${dir}/mcp.json" <<'JSON'
{
  "_vars": { "EP": { "config": "some_endpoint", "default": "https://default.example/mcp" } },
  "mcp": { "s": { "type": "http", "url": "{var:EP}" } }
}
JSON
  printf '{ "some_endpoint": "https://global.example/mcp" }\n' >"${dir}/global.jsonc"

  run python3 "${TOOL}" "${dir}/mcp.json" opencode \
    --project "${dir}/proj" --global-config "${dir}/global.jsonc"
  assert_success
  assert_output --partial '"url": "https://global.example/mcp"'
}

@test "an undeclared {var:NAME} fails instead of shipping a literal" {
  # The failure mode worth blocking: a client dialling a URL spelled
  # `{var:...}` looks like a network problem, not a manifest mistake.
  local manifest="${BATS_TEST_TMPDIR}/vars-bad/mcp.json"
  mkdir -p "$(dirname "${manifest}")"
  printf '%s\n' '{"mcp": {"s": {"type": "http", "url": "{var:NOPE}"}}}' >"${manifest}"

  run python3 "${TOOL}" "${manifest}" opencode
  assert_failure
  assert_output --partial 'unresolved {var:NOPE}'
}

@test "a declared var with no config value and no default fails" {
  local manifest="${BATS_TEST_TMPDIR}/vars-empty/mcp.json"
  mkdir -p "$(dirname "${manifest}")"
  printf '%s\n' '{"_vars": {"EP": {"config": "unset_key"}}, "mcp": {"s": {"type": "http", "url": "{var:EP}"}}}' \
    >"${manifest}"

  run python3 "${TOOL}" "${manifest}" opencode
  assert_failure
  assert_output --partial "neither a config value for 'unset_key' nor a default is set"
}

@test "a non-string override is rejected, not treated as unset" {
  # `false`/`0` from a config are an override a type check has to see; a
  # truthiness test would quietly fall back to the default instead, which is the
  # difference between a loud mistake and a URL nobody can explain.
  local dir="${BATS_TEST_TMPDIR}/vars-nonstring"
  mkdir -p "${dir}/proj"
  cat >"${dir}/mcp.json" <<'JSON'
{
  "_vars": { "EP": { "config": "some_endpoint", "default": "https://default.example/mcp" } },
  "mcp": { "s": { "type": "http", "url": "{var:EP}" } }
}
JSON
  printf '{ "some_endpoint": false }\n' >"${dir}/proj/.devbot.project.jsonc"

  run python3 "${TOOL}" "${dir}/mcp.json" opencode \
    --project "${dir}/proj" --global-config /dev/null
  assert_failure
  assert_output --partial "must hold a string"
}

@test "{var:NAME} reads a section-qualified key (nested config node)" {
  local dir="${BATS_TEST_TMPDIR}/vars-section"
  mkdir -p "${dir}/proj"
  cat >"${dir}/mcp.json" <<'JSON'
{
  "_vars": { "EP": { "section": "signoz", "config": "mcp_url" } },
  "mcp": { "s": { "type": "http", "url": "{var:EP}" } }
}
JSON
  printf '{ "signoz": { "mcp_url": "https://global.example/mcp" } }\n' \
    >"${dir}/global.jsonc"
  printf '{ "signoz": { "mcp_url": "https://project.example/mcp" } }\n' \
    >"${dir}/proj/.devbot.project.jsonc"

  run python3 "${TOOL}" "${dir}/mcp.json" opencode \
    --project "${dir}/proj" --global-config "${dir}/global.jsonc"
  assert_success
  assert_output --partial '"url": "https://project.example/mcp"'
}

@test "a section-qualified var with no value names the dotted key" {
  local dir="${BATS_TEST_TMPDIR}/vars-section-unset"
  mkdir -p "${dir}/proj"
  cat >"${dir}/mcp.json" <<'JSON'
{
  "_vars": { "EP": { "section": "signoz", "config": "mcp_url" } },
  "mcp": { "s": { "type": "http", "url": "{var:EP}" } }
}
JSON
  printf '{ "signoz": { } }\n' >"${dir}/global.jsonc"

  run python3 "${TOOL}" "${dir}/mcp.json" opencode \
    --project "${dir}/proj" --global-config "${dir}/global.jsonc"
  assert_failure
  assert_output --partial "'signoz.mcp_url'"
}

@test "--batch reports an unconfigured var as skipped, not broken" {
  # A module whose endpoint lives in the user's config is merely unconfigured:
  # the harness must skip its servers and keep registering every other module,
  # where a malformed manifest is a real failure the run should surface.
  local dir="${BATS_TEST_TMPDIR}/batch-skip"
  mkdir -p "${dir}/needs-config" "${dir}/good"
  printf '%s\n' '{"_vars":{"EP":{"section":"signoz","config":"mcp_url"}},"mcp":{"s":{"type":"http","url":"{var:EP}"}}}' \
    >"${dir}/needs-config/mcp.json"
  printf '%s\n' '{"mcp":{"g":{"type":"http","url":"https://good.example/mcp"}}}' \
    >"${dir}/good/mcp.json"

  run python3 "${TOOL}" --batch --harness opencode \
    "${dir}/needs-config/mcp.json" "${dir}/good/mcp.json" \
    --project "${dir}" --global-config /dev/null
  assert_success
  assert_output --partial '"module": "good", "servers"'
  assert_output --partial '"module": "needs-config", "skipped"'
  refute_output --partial '"error"'
}

@test "a falsey _vars default is a manifest error, never an unconfigured skip" {
  # `default: false` is a broken declaration, and the batch must say so: a
  # "skipped" record would report it as the user's missing config instead.
  local dir="${BATS_TEST_TMPDIR}/batch-falsey-default"
  mkdir -p "${dir}/bad"
  printf '%s\n' '{"_vars":{"EP":{"config":"ep","default":false}},"mcp":{"s":{"type":"http","url":"{var:EP}"}}}' \
    >"${dir}/bad/mcp.json"

  run python3 "${TOOL}" --batch --harness opencode "${dir}/bad/mcp.json" \
    --project "${dir}" --global-config /dev/null
  assert_success
  assert_output --partial '"error"'
  refute_output --partial '"skipped"'
}

@test "a non-string _vars config is rejected even when a default exists" {
  # `config: false` next to a default used to skip the lookup silently, hiding
  # the typo and making the documented override unreachable.
  local dir="${BATS_TEST_TMPDIR}/vars-bad-config"
  mkdir -p "${dir}"
  cat >"${dir}/mcp.json" <<'JSON'
{
  "_vars": { "EP": { "config": false, "default": "https://default.example/mcp" } },
  "mcp": { "s": { "type": "http", "url": "{var:EP}" } }
}
JSON

  run python3 "${TOOL}" "${dir}/mcp.json" opencode \
    --project "${dir}" --global-config /dev/null
  assert_failure
  assert_output --partial "config must be a non-empty string"
}

@test "a whitespace-only config value is unset, not an endpoint" {
  # `"   "` passes a string check but no client can dial it: treat it as unset
  # so the default answers (or the var reports as unconfigured).
  local dir="${BATS_TEST_TMPDIR}/vars-blank"
  mkdir -p "${dir}/proj"
  cat >"${dir}/with-default.json" <<'JSON'
{
  "_vars": { "EP": { "config": "ep", "default": "https://default.example/mcp" } },
  "mcp": { "s": { "type": "http", "url": "{var:EP}" } }
}
JSON
  cat >"${dir}/no-default.json" <<'JSON'
{
  "_vars": { "EP": { "config": "ep" } },
  "mcp": { "s": { "type": "http", "url": "{var:EP}" } }
}
JSON
  printf '{ "ep": "   " }\n' >"${dir}/proj/.devbot.project.jsonc"

  run python3 "${TOOL}" "${dir}/with-default.json" opencode \
    --project "${dir}/proj" --global-config /dev/null
  assert_success
  assert_output --partial '"url": "https://default.example/mcp"'

  run python3 "${TOOL}" "${dir}/no-default.json" opencode \
    --project "${dir}/proj" --global-config /dev/null
  assert_failure
  assert_output --partial "neither a config value"
}
