#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/mcp_key_is_current_tests.bats
# Tests for mcp_key_is_current.py — the skip-if-unchanged guard used by
# reset.sh (audit-32 NOTE: reinit byte-idempotency).
#
# reset.sh runs before init on every reinit and drops module-managed MCP keys
# so init re-registers them fresh. Dropping a key that ALREADY matches its
# module template is pure churn: init re-appends it at the end of the mcp map,
# reordering keys so the second reinit produces a different opencode.jsonc than
# the first. This helper reports whether removal is needed (key stale) so reset
# only touches genuinely outdated entries.
#
# The module template is the canonical mcp.json, translated to the harness
# shape being compared (mcp_translate.py). Placeholders are compared
# placeholder-insensitively: __GPU_ENABLED__ accepts any resolved string,
# __DEV_BOT_ROOT__ requires the suffix to match, and {env:VAR} values are
# current whether the config holds the literal, a resolved value, or omits the
# key entirely.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../.." && pwd)"
  TOOL="${PROJECT_ROOT}/src/_shared/mcp_key_is_current.py"

  WORK="$(mktemp -d)"

  # Canonical module manifest (single source, harness-agnostic).
  cat > "$WORK/qmd-module.json" <<'JSON_EOF'
{
  "mcp": {
    "qmd": {
      "type": "stdio",
      "command": ["qmd", "mcp"],
      "env": {
        "QMD_LLAMA_GPU": "__GPU_ENABLED__",
        "QMD_EXPAND_CONTEXT_SIZE": "512"
      }
    }
  }
}
JSON_EOF

  cat > "$WORK/devbot-tools-module.json" <<'JSON_EOF'
{
  "mcp": {
    "devbot-tools": { "type": "stdio", "command": ["x"] }
  }
}
JSON_EOF

  # A module that ships its server disabled by default.
  cat > "$WORK/disabled-module.json" <<'JSON_EOF'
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

  # opencode runtime config with module-managed servers registered.
  cat > "$WORK/opencode.jsonc" <<'JSONC_EOF'
{
  // opencode runtime config
  "mcp": {
    "devbot-tools": { "type": "local", "command": ["x"] },
    "qmd": { "type": "local", "command": ["qmd", "mcp"], "environment": { "QMD_LLAMA_GPU": "cuda", "QMD_EXPAND_CONTEXT_SIZE": "512" } }
  }
}
JSONC_EOF
}

teardown() {
  rm -rf "$WORK" 2>/dev/null || true
}

@test "exit 0 when the config's enabled differs from the module default (user-owned)" {
  # `enabled` is the user's switch. Once the config carries one, the module's
  # declared default must not make the entry stale — otherwise reset drops it,
  # init re-registers the default, and a routine reinit silently undoes the
  # user's choice.
  cat > "$WORK/user-enabled.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "chrome-devtools": {
      "type": "local",
      "command": ["bash", "-c", "exec bash .opencode/chrome-devtools-serve.mcp.sh"],
      "enabled": true
    }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/user-enabled.jsonc" "$WORK/disabled-module.json" "chrome-devtools" opencode
  assert_success
}

@test "exit 1 when the config has no enabled opinion yet (the default must land)" {
  # The other half of the rule: a config that expresses no opinion IS stale, so
  # a release newly declaring `enabled` still reaches existing installs.
  cat > "$WORK/no-enabled.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "chrome-devtools": {
      "type": "local",
      "command": ["bash", "-c", "exec bash .opencode/chrome-devtools-serve.mcp.sh"]
    }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/no-enabled.jsonc" "$WORK/disabled-module.json" "chrome-devtools" opencode
  assert_failure
}

@test "exit 0 when opencode def matches translated canonical (no removal)" {
  run python3 "$TOOL" "$WORK/opencode.jsonc" "$WORK/qmd-module.json" "qmd" opencode
  assert_success
}

@test "exit 0 when __GPU_ENABLED__ resolves to any config GPU value" {
  # cuda (Linux), metal (macOS) or false (no GPU) are all current.
  sed -i 's/"QMD_LLAMA_GPU": "cuda"/"QMD_LLAMA_GPU": "metal"/' "$WORK/opencode.jsonc"
  run python3 "$TOOL" "$WORK/opencode.jsonc" "$WORK/qmd-module.json" "qmd" opencode
  assert_success
}

@test "exit 0 when --gpu matches the config value (no churn)" {
  # The caller passes the currently-correct host GPU value; a matching config
  # value is current — nothing to refresh.
  run python3 "$TOOL" "$WORK/opencode.jsonc" "$WORK/qmd-module.json" "qmd" opencode --gpu cuda
  assert_success
}

@test "exit 1 when --gpu differs from the config value (stale, audit-03 §4)" {
  # A stale/wrong resolved GPU value must be dropped so init re-registers the
  # correct one — e.g. "false" frozen from an older devbot on a GPU host.
  run python3 "$TOOL" "$WORK/opencode.jsonc" "$WORK/qmd-module.json" "qmd" opencode --gpu metal
  assert_failure
}

@test "exit 1 when --gpu is given but the config omits the placeholder key" {
  cat > "$WORK/no-gpu-key.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "qmd": { "type": "local", "command": ["qmd", "mcp"], "environment": { "QMD_EXPAND_CONTEXT_SIZE": "512" } }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/no-gpu-key.jsonc" "$WORK/qmd-module.json" "qmd" opencode --gpu cuda
  assert_failure
}

@test "exit 0 when .mcp.json def matches canonical translated to claudecode" {
  cat > "$WORK/.mcp.json" <<'JSONC_EOF'
{
  "mcpServers": {
    "qmd": { "type": "stdio", "command": "qmd", "args": ["mcp"], "env": { "QMD_LLAMA_GPU": "false", "QMD_EXPAND_CONTEXT_SIZE": "512" } }
  }
}
JSONC_EOF

  run python3 "$TOOL" "$WORK/.mcp.json" "$WORK/qmd-module.json" "qmd" claudecode
  assert_success
}

@test "exit 1 when command differs from module template (stale)" {
  cat > "$WORK/stale-config.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "qmd": { "type": "local", "command": ["qmd", "OLD-COMMAND"], "environment": { "QMD_LLAMA_GPU": "cuda", "QMD_EXPAND_CONTEXT_SIZE": "512" } }
  }
}
JSONC_EOF

  run python3 "$TOOL" "$WORK/stale-config.jsonc" "$WORK/qmd-module.json" "qmd" opencode
  assert_failure
}

@test "exit 1 when env shape differs (audit-28 stale qmd env: boolean GPU)" {
  cat > "$WORK/old-env-config.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "qmd": { "type": "local", "command": ["qmd", "mcp"], "environment": { "QMD_LLAMA_GPU": true, "QMD_EXPAND_CONTEXT_SIZE": "512" } }
  }
}
JSONC_EOF

  run python3 "$TOOL" "$WORK/old-env-config.jsonc" "$WORK/qmd-module.json" "qmd" opencode
  assert_failure
}

@test "exit 1 when config entry still carries legacy enabled field" {
  # Pre-consolidation configs have "enabled": true; the translated canonical
  # template has none — stale, so reset drops and init re-registers clean.
  cat > "$WORK/enabled-config.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "qmd": { "type": "local", "command": ["qmd", "mcp"], "enabled": true, "environment": { "QMD_LLAMA_GPU": "cuda", "QMD_EXPAND_CONTEXT_SIZE": "512" } }
  }
}
JSONC_EOF

  run python3 "$TOOL" "$WORK/enabled-config.jsonc" "$WORK/qmd-module.json" "qmd" opencode
  assert_failure
}

@test "exit 0 when key absent from config (nothing to remove)" {
  cat > "$WORK/no-qmd.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "devbot-tools": { "type": "local", "command": ["x"] }
  }
}
JSONC_EOF

  run python3 "$TOOL" "$WORK/no-qmd.jsonc" "$WORK/qmd-module.json" "qmd" opencode
  assert_success
}

@test "exit 0 when key no longer declared by module template" {
  cat > "$WORK/no-qmd-module.json" <<'JSON_EOF'
{
  "mcp": {
    "other": { "type": "stdio", "command": ["other"] }
  }
}
JSON_EOF

  run python3 "$TOOL" "$WORK/opencode.jsonc" "$WORK/no-qmd-module.json" "qmd" opencode
  assert_success
}

@test "exit 0 when __DEV_BOT_ROOT__ suffix matches; exit 1 on drift or missing key" {
  cat > "$WORK/mdctx-module.json" <<'JSON_EOF'
{
  "mcp": {
    "mdctx": {
      "type": "stdio",
      "command": ["mdctx-mcp"],
      "env": {
        "MDCTX_ROOT": "__DEV_BOT_ROOT__/storage/global-memories",
        "MDCTX_INDEX": "__DEV_BOT_ROOT__/storage/.mdctx/context-index.json"
      }
    }
  }
}
JSON_EOF

  # Match: root resolved to /opt/dev-bot, suffixes intact.
  cat > "$WORK/mdctx-config.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "mdctx": { "type": "local", "command": ["mdctx-mcp"], "environment": {
      "MDCTX_ROOT": "/opt/dev-bot/storage/global-memories",
      "MDCTX_INDEX": "/opt/dev-bot/storage/.mdctx/context-index.json" } }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/mdctx-config.jsonc" "$WORK/mdctx-module.json" "mdctx" opencode
  assert_success

  # Drift: one resolved path moved outside the template layout.
  cat > "$WORK/mdctx-stale-config.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "mdctx": { "type": "local", "command": ["mdctx-mcp"], "environment": {
      "MDCTX_ROOT": "/opt/dev-bot/elsewhere/global-memories",
      "MDCTX_INDEX": "/opt/dev-bot/storage/.mdctx/context-index.json" } }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/mdctx-stale-config.jsonc" "$WORK/mdctx-module.json" "mdctx" opencode
  assert_failure

  # Missing env key entirely (config predates the env block).
  cat > "$WORK/mdctx-noenv-config.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "mdctx": { "type": "local", "command": ["mdctx-mcp"] }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/mdctx-noenv-config.jsonc" "$WORK/mdctx-module.json" "mdctx" opencode
  assert_failure
}

@test "{env:VAR} values are current: {env:} literal (opencode), \${} native (claudecode), or absent" {
  cat > "$WORK/signoz-module.json" <<'JSON_EOF'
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

  # opencode holds the literal {env:...} — opencode interpolates at launch.
  cat > "$WORK/signoz-opencode.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "signoz": { "type": "local", "command": ["signoz-mcp-server"], "environment": {
      "SIGNOZ_URL": "https://signoz.get-e.com", "SIGNOZ_API_KEY": "{env:SIGNOZ_AUTH_TOKEN}" } }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/signoz-opencode.jsonc" "$WORK/signoz-module.json" "signoz" opencode
  assert_success

  # claudecode holds the native ${VAR} token — Claude Code expands it at
  # launch; never a registration-resolved plaintext value.
  cat > "$WORK/signoz-claude-native.json" <<'JSONC_EOF'
{
  "mcpServers": {
    "signoz": { "type": "stdio", "command": "signoz-mcp-server", "env": {
      "SIGNOZ_URL": "https://signoz.get-e.com", "SIGNOZ_API_KEY": "${SIGNOZ_AUTH_TOKEN}" } }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/signoz-claude-native.json" "$WORK/signoz-module.json" "signoz" claudecode
  assert_success

  # Config omits the key entirely — still current.
  cat > "$WORK/signoz-claude-noenv.json" <<'JSONC_EOF'
{
  "mcpServers": {
    "signoz": { "type": "stdio", "command": "signoz-mcp-server", "env": { "SIGNOZ_URL": "https://signoz.get-e.com" } }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/signoz-claude-noenv.json" "$WORK/signoz-module.json" "signoz" claudecode
  assert_success
}

@test "header {env:VAR} refs are current: token spelling or a resolved value" {
  cat > "$WORK/sentry-module.json" <<'JSON_EOF'
{
  "mcp": {
    "sentry": {
      "type": "http",
      "url": "https://mcp.sentry.dev/mcp",
      "oauth": false,
      "headers": { "Authorization": "Sentry-Bearer {env:SENTRY_ACCESS_TOKEN}" }
    }
  }
}
JSON_EOF

  # opencode holds the {env:VAR} token verbatim — matches after normalization.
  cat > "$WORK/sentry-opencode.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "sentry": { "type": "remote", "url": "https://mcp.sentry.dev/mcp", "oauth": false,
      "headers": { "Authorization": "Sentry-Bearer {env:SENTRY_ACCESS_TOKEN}" } }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/sentry-opencode.jsonc" "$WORK/sentry-module.json" "sentry" opencode
  assert_success

  # A config holding the token already resolved is current too — no churn, the
  # same tolerance env values get.
  cat > "$WORK/sentry-resolved.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "sentry": { "type": "remote", "url": "https://mcp.sentry.dev/mcp", "oauth": false,
      "headers": { "Authorization": "Sentry-Bearer sntrys_abc123" } }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/sentry-resolved.jsonc" "$WORK/sentry-module.json" "sentry" opencode
  assert_success

  # Stale for a real reason (the URL moved) — the header tolerance must not mask it.
  cat > "$WORK/sentry-stale.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "sentry": { "type": "remote", "url": "https://old.example.com/mcp", "oauth": false,
      "headers": { "Authorization": "Sentry-Bearer {env:SENTRY_ACCESS_TOKEN}" } }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/sentry-stale.jsonc" "$WORK/sentry-module.json" "sentry" opencode
  assert_failure
}

# ── opencode-v2 shape: servers nested under mcp.servers ──────────────────────
# A v2 config nests its servers one level deeper than the v1 shape this tool
# was written for. Reading only the v1 path reports the key ABSENT — "trivially
# current" — so a stale entry survives every reinit: that is how a project kept
# launching a playwright wrapper dev-bot no longer ships, and every session
# logged `MCP server process exited with code 1`.
_playwright_module() {
  cat > "$WORK/playwright-module.json" <<'JSON_EOF'
{
  "mcp": {
    "playwright": { "type": "http", "url": "http://127.0.0.1:18505/mcp", "enabled": false }
  }
}
JSON_EOF
}

@test "v2: exit 1 when mcp.servers holds the pre-gateway local launcher" {
  _playwright_module
  cat > "$WORK/v2-stale.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "servers": {
      "playwright": {
        "type": "local",
        "command": ["bash", "-c", "exec node .opencode/playwright-mcp-wrapper.js docker run --rm -i mcp/playwright"],
        "disabled": false
      }
    }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/v2-stale.jsonc" "$WORK/playwright-module.json" "playwright" opencode-v2
  assert_failure
}

@test "v2: exit 0 when mcp.servers already holds the gateway entry" {
  _playwright_module
  cat > "$WORK/v2-current.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "servers": {
      "playwright": { "type": "remote", "url": "http://127.0.0.1:18505/mcp", "disabled": true }
    }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/v2-current.jsonc" "$WORK/playwright-module.json" "playwright" opencode-v2
  assert_success
}

@test "v2: the user's disabled:false is not staleness" {
  # V2 inverts enablement, so the user's switch lands on `disabled`. It is as
  # user-owned as v1's `enabled`: a routine reinit must not undo it.
  _playwright_module
  cat > "$WORK/v2-user-on.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "servers": {
      "playwright": { "type": "remote", "url": "http://127.0.0.1:18505/mcp", "disabled": false }
    }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/v2-user-on.jsonc" "$WORK/playwright-module.json" "playwright" opencode-v2
  assert_success
}

@test "v2: exit 1 when the config carries no disabled opinion yet" {
  _playwright_module
  cat > "$WORK/v2-no-opinion.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "servers": {
      "playwright": { "type": "remote", "url": "http://127.0.0.1:18505/mcp" }
    }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/v2-no-opinion.jsonc" "$WORK/playwright-module.json" "playwright" opencode-v2
  assert_failure
}

@test "v2: a key still flat under mcp (mid-upgrade) is compared, not ignored" {
  _playwright_module
  cat > "$WORK/v2-legacy.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "playwright": { "type": "remote", "url": "http://127.0.0.1:18505/mcp", "disabled": true }
  }
}
JSONC_EOF
  run python3 "$TOOL" "$WORK/v2-legacy.jsonc" "$WORK/playwright-module.json" "playwright" opencode-v2
  assert_success

  sed -i 's|http://127.0.0.1:18505/mcp|http://127.0.0.1:18999/mcp|' "$WORK/v2-legacy.jsonc"
  run python3 "$TOOL" "$WORK/v2-legacy.jsonc" "$WORK/playwright-module.json" "playwright" opencode-v2
  assert_failure
}

@test "cwd dev-bot pinned on the config's own directory is not staleness" {
  # ensure-mcp-cwd writes `cwd` AFTER registration, so no template carries it.
  # Comparing it makes every refreshed entry stale again on the next reinit —
  # remove, re-append, forever.
  _playwright_module
  cat > "$WORK/v2-pinned.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "servers": {
      "playwright": {
        "type": "local",
        "command": ["bash", "-c", "exec bash .opencode/playwright-serve.mcp.sh"],
        "cwd": "@@DIR@@"
      }
    }
  }
}
JSONC_EOF
  sed -i "s|@@DIR@@|${WORK}|" "$WORK/v2-pinned.jsonc"
  cat > "$WORK/playwright-local-module.json" <<'JSON_EOF'
{
  "mcp": {
    "playwright": {
      "type": "stdio",
      "command": ["bash", "-c", "exec bash {harness-dir}/playwright-serve.mcp.sh"]
    }
  }
}
JSON_EOF
  run python3 "$TOOL" "$WORK/v2-pinned.jsonc" "$WORK/playwright-local-module.json" "playwright" opencode-v2
  assert_success

  # A cwd pointing somewhere else is the user's, and stays compared.
  sed -i "s|\"${WORK}\"|\"/somewhere/else\"|" "$WORK/v2-pinned.jsonc"
  run python3 "$TOOL" "$WORK/v2-pinned.jsonc" "$WORK/playwright-local-module.json" "playwright" opencode-v2
  assert_failure
}

@test "cwd tolerance is v2-only: another harness still reads an undeclared cwd as stale" {
  # Only opencode-v2 stamps `cwd` itself. On any other harness a cwd is the
  # user's, so tolerating it would report a divergent entry as current and skip
  # the refresh for good.
  cat > "$WORK/v1-cwd.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "playwright": {
      "type": "local",
      "command": ["bash", "-c", "exec bash .opencode/playwright-serve.mcp.sh"],
      "cwd": "@@DIR@@"
    }
  }
}
JSONC_EOF
  sed -i "s|@@DIR@@|${WORK}|" "$WORK/v1-cwd.jsonc"
  cat > "$WORK/playwright-local-module.json" <<'JSON_EOF'
{
  "mcp": {
    "playwright": {
      "type": "stdio",
      "command": ["bash", "-c", "exec bash {harness-dir}/playwright-serve.mcp.sh"]
    }
  }
}
JSON_EOF
  run python3 "$TOOL" "$WORK/v1-cwd.jsonc" "$WORK/playwright-local-module.json" "playwright" opencode
  assert_failure
}

@test "cwd tolerance is local-only: a remote entry carrying one stays stale" {
  # dev-bot stamps `cwd` only on local servers, so a remote entry with one is
  # the user's field — tolerating it would report a divergent entry as current.
  _playwright_module
  cat > "$WORK/v2-remote-cwd.jsonc" <<'JSONC_EOF'
{
  "mcp": {
    "servers": {
      "playwright": {
        "type": "remote",
        "url": "http://127.0.0.1:18505/mcp",
        "cwd": "@@DIR@@"
      }
    }
  }
}
JSONC_EOF
  sed -i "s|@@DIR@@|${WORK}|" "$WORK/v2-remote-cwd.jsonc"
  run python3 "$TOOL" "$WORK/v2-remote-cwd.jsonc" "$WORK/playwright-module.json" "playwright" opencode-v2
  assert_failure
}
