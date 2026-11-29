#!/usr/bin/env bats
# =============================================================================
# src/agentic/opencodebase-index/tests/opencodebase-index_tests.bats
# Tests for the opencodebase-index module (MCP-based, no local tool).
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  FIXTURES="$TEST_DIR/fixtures"
}

# ── Module structure ──────────────────────────────────────────────────────────

@test "opencode integration is the plugin (not a redundant MCP entry)" {
  # For opencode the package is integrated as a plugin, which itself spawns the
  # MCP server — registering it as an MCP too would double-load it. The
  # canonical mcp.json therefore serves claudecode only; the opencode
  # registration adapter skips this server (plugin-precedence rule).
  local plugin_config="$MODULE_DIR/plugin.opencode.json"
  [ -f "$plugin_config" ]
  run grep -q 'opencode-codebase-index' "$plugin_config"
  assert_success
  [ -f "$MODULE_DIR/mcp.json" ]
  [ ! -f "$MODULE_DIR/mcp.opencode.json" ]
  [ ! -f "$MODULE_DIR/mcp.claudecode.json" ]
}

@test "canonical mcp.json declares opencodebase-index with harness tokens" {
  # {harness-dir} resolves the EPIPE wrapper path (.opencode/.claude); {host}
  # resolves the server's config-location arg (opencode/claude).
  local mcp_config="$MODULE_DIR/mcp.json"
  [ -f "$mcp_config" ]
  run grep -q 'opencodebase-index-mcp' "$mcp_config"
  assert_success
  run grep -c '{harness-dir}/opencodebase-index-mcp-wrapper.js' "$mcp_config"
  assert_equal "$output" "1"
  run grep -c -- '--host {host}' "$mcp_config"
  assert_equal "$output" "1"
  run grep -c '"enabled"' "$mcp_config"
  assert_equal "$output" "0"
}

@test "claudecode translation routes through the EPIPE wrapper with --host claude" {
  # Translate the canonical manifest and assert the claudecode launch shape.
  PROJECT_ROOT="$(cd "$MODULE_DIR/../../.." && pwd)"
  run python3 "$PROJECT_ROOT/src/_shared/mcp_translate.py" "$MODULE_DIR/mcp.json" claudecode
  assert_success
  assert_output --partial 'node .claude/opencodebase-index-mcp-wrapper.js npx'
  assert_output --regexp -- '--host claude[" ]'
  refute_output --partial 'claudecode'
}

@test "init.sh: declares the shared EPIPE wrapper for the harness to link" {
  # The harness owns the link (harness_assets_tests creates it): a link made
  # here would be a stale sweep's target, since only declarations are spared.
  run python3 - "$MODULE_DIR/harness-assets.json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
entry = next(e for e in data["mcp"] if e["name"] == "opencodebase-index-mcp-wrapper.js")
print(entry["path"])
PY
  assert_success
  assert_output "{devbot-root}/src/_shared/mcp-stdio-wrapper.js"
}

@test "init.sh: the config endpoint comes from OLLAMA_API_URL" {
  # One env var names the Ollama endpoint everywhere: the model-pull helper reads
  # OLLAMA_API_URL (src/_shared/functions.sh) and this module's config must use
  # the same name (OLLAMA_LOCAL_API was drift).
  local tmpdir
  tmpdir="$(mktemp -d)"
  printf '{\n  "harness": "opencode"\n}\n' \
    > "${tmpdir}/.devbot.project.jsonc"

  run env OLLAMA_API_URL="http://ollama.example:9999" bash "$MODULE_DIR/init.sh" "${tmpdir}"

  assert_success
  run grep -q '"baseUrl": "http://ollama.example:9999/v1"' "${tmpdir}/.opencode/codebase-index.json"
  assert_success

  rm -rf "${tmpdir}"
}

# ── Stale-index migration on init ─────────────────────────────────────────────

# Fake `npx` on PATH that records its argv and succeeds — lets the tests assert
# a background reindex was launched without hitting the network.
_install_fake_npx() {
  local bin_dir="$1"
  cat > "${bin_dir}/npx" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${NPX_CALL_LOG}"
exit 0
STUB
  chmod +x "${bin_dir}/npx"
}

# Fake package dir carrying the schema-version constants the module greps for.
_install_fake_pkg() {
  local pkg_dir="$1"
  mkdir -p "${pkg_dir}/dist"
  cat > "${pkg_dir}/dist/cli.js" <<'JS'
var CALL_GRAPH_RESOLUTION_VERSION = "9";
var SWIFT_PARSER_VERSION = "2";
var METAL_PARSER_VERSION = "1";
var SYMBOL_EXTRACTOR_VERSION = "1";
JS
}

# Create an index DB whose per-catalog schema metadata is set from the args.
# Usage: _install_index_db <db> <catalog> <callgraph> <swift> <metal> <symbol>
_install_index_db() {
  python3 - "$@" <<'PY'
import sqlite3, sys
db, catalog, callgraph, swift, metal, symbol = sys.argv[1:7]
con = sqlite3.connect(db)
con.execute("CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT)")
rows = {
    f"index.callGraphResolutionVersion.{catalog}": callgraph,
    f"index.parser.swiftVersion.{catalog}": swift,
    f"index.parser.metalVersion.{catalog}": metal,
    f"index.symbolExtractorVersion.{catalog}": symbol,
}
con.executemany("INSERT INTO metadata (key, value) VALUES (?, ?)", rows.items())
con.commit()
con.close()
PY
}

# Poll briefly for a file a detached process creates (no `seq` — BSD-safe).
_wait_for_file() {
  local f="$1" i=0
  while [[ "${i}" -lt 25 ]]; do
    [[ -f "${f}" ]] && return 0
    sleep 0.2
    i=$((i + 1))
  done
  return 1
}

_setup_index_project() {
  local tmpdir="$1" bin_dir="$2" catalog="$3" callgraph="$4" swift="$5" metal="$6" symbol="$7"
  printf '{\n  "harness": "opencode"\n}\n' \
    > "${tmpdir}/.devbot.project.jsonc"
  mkdir -p "${tmpdir}/.opencode/index"
  : > "${tmpdir}/.opencode/index/file-hashes.${catalog}.json"
  _install_index_db "${tmpdir}/.opencode/index/codebase.db" \
    "${catalog}" "${callgraph}" "${swift}" "${metal}" "${symbol}"
  _install_fake_pkg "${tmpdir}/pkg"
  _install_fake_npx "${bin_dir}"
  export DEV_BOT_CODEBASE_INDEX_PKG_DIR="${tmpdir}/pkg"
  export NPX_CALL_LOG="${tmpdir}/npx.log"
  export PATH="${bin_dir}:${PATH}"
}

@test "init.sh reports an up-to-date index without reindexing" {
  local tmpdir bin_dir
  tmpdir="$(mktemp -d)"
  bin_dir="$(mktemp -d)"
  _setup_index_project "${tmpdir}" "${bin_dir}" "d7473cb74ee8d342" "9" "2" "1" "1"

  run bash "$MODULE_DIR/init.sh" "${tmpdir}"

  assert_success
  assert_output --partial "codebase index up to date"
  [ ! -f "${NPX_CALL_LOG}" ]

  rm -rf "${tmpdir}" "${bin_dir}"
}

@test "init.sh reindexes a stale index in the background" {
  local tmpdir bin_dir
  tmpdir="$(mktemp -d)"
  bin_dir="$(mktemp -d)"
  _setup_index_project "${tmpdir}" "${bin_dir}" "d7473cb74ee8d342" "4" "1" "1" "1"

  run bash "$MODULE_DIR/init.sh" "${tmpdir}"

  assert_success
  assert_output --partial "codebase index is out of date"
  assert_output --partial "reindexing in the background as of"
  _wait_for_file "${NPX_CALL_LOG}" || fail "detached reindex did not start within 5s"
  run cat "${NPX_CALL_LOG}"
  assert_output --partial "cbi index --project ${tmpdir} --host opencode"

  rm -rf "${tmpdir}" "${bin_dir}"
}

@test "init.sh detects a symbol-extractor version mismatch as stale" {
  local tmpdir bin_dir
  tmpdir="$(mktemp -d)"
  bin_dir="$(mktemp -d)"
  # callgraph and swift match the package; symbolExtractorVersion does not.
  _setup_index_project "${tmpdir}" "${bin_dir}" "d7473cb74ee8d342" "9" "2" "1" "0"

  run bash "$MODULE_DIR/init.sh" "${tmpdir}"

  assert_success
  assert_output --partial "codebase index is out of date"
  _wait_for_file "${NPX_CALL_LOG}" || fail "detached reindex did not start within 5s"

  rm -rf "${tmpdir}" "${bin_dir}"
}

@test "init.sh falls back to a background reindex when the state is unknown" {
  local tmpdir bin_dir
  tmpdir="$(mktemp -d)"
  bin_dir="$(mktemp -d)"
  # Index dir present but no file-hashes catalog file → state unknown.
  printf '{\n  "harness": "opencode"\n}\n' \
    > "${tmpdir}/.devbot.project.jsonc"
  mkdir -p "${tmpdir}/.opencode/index"
  : > "${tmpdir}/.opencode/index/codebase.db"
  _install_fake_npx "${bin_dir}"
  export DEV_BOT_CODEBASE_INDEX_PKG_DIR="${tmpdir}/pkg"
  export NPX_CALL_LOG="${tmpdir}/npx.log"
  export PATH="${bin_dir}:${PATH}"

  run bash "$MODULE_DIR/init.sh" "${tmpdir}"

  assert_success
  assert_output --partial "codebase index status unknown"
  assert_output --partial "reindexing in the background as of"
  _wait_for_file "${NPX_CALL_LOG}" || fail "detached reindex did not start within 5s"

  rm -rf "${tmpdir}" "${bin_dir}"
}

@test "init.sh skips the indexer when no index exists" {
  local tmpdir bin_dir
  tmpdir="$(mktemp -d)"
  bin_dir="$(mktemp -d)"
  printf '{\n  "harness": "opencode"\n}\n' \
    > "${tmpdir}/.devbot.project.jsonc"
  _install_fake_npx "${bin_dir}"

  export NPX_CALL_LOG="${tmpdir}/npx.log"
  export PATH="${bin_dir}:${PATH}"
  run bash "$MODULE_DIR/init.sh" "${tmpdir}"

  assert_success
  [ ! -f "${NPX_CALL_LOG}" ]

  rm -rf "${tmpdir}" "${bin_dir}"
}

# ── reset.sh ──────────────────────────────────────────────────────────────────

# A sandbox devbot root (holding the global config the disabled-module lookup
# reads) plus a project carrying a config file and an index store. Prints
# "<root> <project>".
_reset_fixture() {
  local provider="$1" root project
  root="$(mktemp -d)"
  project="$(mktemp -d)"
  printf '{"codebase_index_provider": "%s"}\n' "${provider}" > "${root}/.devbot.global.jsonc"
  mkdir -p "${project}/.opencode/index"
  : > "${project}/.opencode/index/codebase.db"
  : > "${project}/.opencode/codebase-index.json"
  printf '%s %s\n' "${root}" "${project}"
}

@test "reset: a retired engine loses its index store too" {
  # A provider flip presents itself as "this module is disabled", and reinit
  # runs every module's reset.sh — disabled ones included. Nothing will read the
  # store again, so config-only removal would leave it behind for good.
  local root project
  read -r root project <<<"$(_reset_fixture codebase-memory)"

  run env DEV_BOT_ROOT="${root}" bash "${MODULE_DIR}/reset.sh" "${project}"

  assert_success
  [ ! -d "${project}/.opencode/index" ]
  [ ! -f "${project}/.opencode/codebase-index.json" ]

  rm -rf "${root}" "${project}"
}

@test "reset: keeps the unselected harness's config and index" {
  # Only the selected harness is dev-bot-managed: switching harness must not
  # delete the tree this project no longer owns.
  local root project
  read -r root project <<<"$(_reset_fixture codebase-memory)"
  mkdir -p "${project}/.claude/index"
  : > "${project}/.claude/index/codebase.db"
  : > "${project}/.claude/codebase-index.json"

  run env DEV_BOT_ROOT="${root}" bash "${MODULE_DIR}/reset.sh" "${project}"

  assert_success
  [ -f "${project}/.claude/codebase-index.json" ]
  [ -d "${project}/.claude/index" ]
  [ ! -f "${project}/.opencode/codebase-index.json" ]

  rm -rf "${root}" "${project}"
}

@test "reset --full: a malformed modules map still preserves the unselected store" {
  # The disabled set falls back to [] when the config cannot be parsed, which
  # would read as "both harnesses selected". Selection is read from the scalar
  # key instead, so only the selected harness's store goes.
  local root project
  read -r root project <<<"$(_reset_fixture codebase-memory)"
  printf '{"harness": "claudecode", "modules": "bogus", "codebase_index_provider": "codebase-memory"}\n' \
    > "${root}/.devbot.global.jsonc"
  mkdir -p "${project}/.opencode/index" "${project}/.claude/index"
  : > "${project}/.opencode/index/codebase.db"
  : > "${project}/.claude/index/codebase.db"

  run env DEV_BOT_ROOT="${root}" bash "${MODULE_DIR}/reset.sh" "${project}" --full

  assert_success
  [ -d "${project}/.opencode/index" ]
  [ ! -d "${project}/.claude/index" ]

  rm -rf "${root}" "${project}"
}

@test "reset: the active engine keeps its index store" {
  # Still the project's engine: the config is regenerated by init anyway, but
  # the index is expensive to rebuild, so the default must not touch it.
  local root project
  read -r root project <<<"$(_reset_fixture opencodebase-index)"

  run env DEV_BOT_ROOT="${root}" bash "${MODULE_DIR}/reset.sh" "${project}"

  assert_success
  [ -d "${project}/.opencode/index" ]
  [ ! -f "${project}/.opencode/codebase-index.json" ]

  rm -rf "${root}" "${project}"
}

@test "reset --full: prunes the store but preserves the config" {
  local root project
  read -r root project <<<"$(_reset_fixture opencodebase-index)"

  run env DEV_BOT_ROOT="${root}" bash "${MODULE_DIR}/reset.sh" "${project}" --full

  assert_success
  [ ! -d "${project}/.opencode/index" ]
  [ -f "${project}/.opencode/codebase-index.json" ]

  rm -rf "${root}" "${project}"
}

@test "reset: an unreadable global config keeps the index store" {
  # The provider lookup maps "cannot read the provider" onto the same
  # codebase-memory default as a real flip. A corrupt config must not be what
  # deletes a live engine's index, so only a positive answer may prune.
  local root project
  read -r root project <<<"$(_reset_fixture opencodebase-index)"
  printf '{ this is not jsonc\n' > "${root}/.devbot.global.jsonc"

  run env DEV_BOT_ROOT="${root}" bash "${MODULE_DIR}/reset.sh" "${project}"

  assert_success
  assert_output --partial "unreadable; keeping the index store"
  [ -d "${project}/.opencode/index" ]

  rm -rf "${root}" "${project}"
}

@test "reset: resolves DEV_BOT_ROOT before sourcing the shared library" {
  # _shared/functions.sh derives DEV_BOT_ROOT from its own path — one level too
  # deep — and reset.sh is documented for direct invocation. Without this
  # force-resolve a direct call misses the real global config and reads the
  # provider default instead, which is what decides whether the store is
  # destroyed. Behavioural coverage would need a real config the suite must not
  # create, so guard the line that makes the resolution correct.
  local resolve_line source_line
  resolve_line="$(grep -n '^DEV_BOT_ROOT=' "${MODULE_DIR}/reset.sh" | cut -d: -f1)"
  source_line="$(grep -n '^source "${MODULE_DIR}/functions.sh"' "${MODULE_DIR}/reset.sh" | cut -d: -f1)"
  [ -n "${resolve_line}" ] && [ -n "${source_line}" ]
  [ "${resolve_line}" -lt "${source_line}" ]
}

@test "install script exists" {
  [ -f "$MODULE_DIR/install.sh" ]
}

@test "init script exists" {
  [ -f "$MODULE_DIR/init.sh" ]
}

@test "skill file exists" {
  [ -f "$MODULE_DIR/skills/SKILL.md" ]
}

@test "skill file has frontmatter" {
  run head -1 "$MODULE_DIR/skills/SKILL.md"
  assert_output --partial "---"
}

@test "up removes only its own index lock, not a same-named file elsewhere" {
  # The EISDIR recovery used to find every indexing.lock by name up to depth 3.
  local proj
  proj="$(mktemp -d)"
  mkdir -p "${proj}/.opencode/index" "${proj}/docs"
  : > "${proj}/.opencode/index/indexing.lock"
  : > "${proj}/docs/indexing.lock"

  # A copied module tree, so sourcing resolves its own functions.sh and the
  # shared library beside it; main is stripped so nothing but the sweep runs.
  local tree
  tree="$(mktemp -d)"
  mkdir -p "${tree}/src/agentic"
  cp -r "${MODULE_DIR}/../../_shared" "${tree}/src/_shared"
  cp -r "${MODULE_DIR}" "${tree}/src/agentic/opencodebase-index"
  sed '/^main "\$@"/d' "${MODULE_DIR}/up.sh" > "${tree}/src/agentic/opencodebase-index/up.sh"

  run bash -c 'source "$1"; PROJECT_DIR="$2"; _remove_stale_indexing_locks' \
    _ "${tree}/src/agentic/opencodebase-index/up.sh" "${proj}"

  assert_success
  [ ! -e "${proj}/.opencode/index/indexing.lock" ]
  [ -f "${proj}/docs/indexing.lock" ]
  rm -r -f "${proj}" "${tree}"
}
