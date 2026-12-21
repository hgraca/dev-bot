#!/usr/bin/env bats
# =============================================================================
# src/agentic/md-search/tests/mdsearch_tests.bats
# Tests for the md-search module (semantic SQLite vector-index engine, sibling
# to mdctx/qmd, selected by memory_search_provider; default engine).
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
}

# ── Module structure ──────────────────────────────────────────────────────────

@test "module ships the standard lifecycle scripts and a functions wrapper" {
  for f in functions.sh pre.sh install.sh update.sh init.sh; do
    [ -f "${MODULE_DIR}/${f}" ] || fail "missing ${f}"
  done
  run bash -n "${MODULE_DIR}/install.sh"
  assert_success
  run bash -n "${MODULE_DIR}/update.sh"
  assert_success
  run bash -n "${MODULE_DIR}/init.sh"
  assert_success
  run bash -n "${MODULE_DIR}/pre.sh"
  assert_success
}

@test "md-search ships no MCP manifest or gateway (CLI-only engine)" {
  [ ! -f "${MODULE_DIR}/mcp.json" ]
  [ ! -f "${MODULE_DIR}/docker-compose.yml" ]
  [ ! -f "${MODULE_DIR}/Dockerfile" ]
}

@test "install.sh installs the md-search package globally via Bun" {
  run grep -q 'bun add -g md-search' "${MODULE_DIR}/install.sh"
  assert_success
  run grep -q 'command -v md-search' "${MODULE_DIR}/install.sh"
  assert_success
  run grep -q 'command -v bun' "${MODULE_DIR}/install.sh"
  assert_success
  run grep -q '_devbot_ensure_bun' "${MODULE_DIR}/install.sh"
  assert_success
  run grep -q '_devbot_ensure_md_search_model' "${MODULE_DIR}/install.sh"
  assert_success
}

@test "install.sh links the Bun global bin onto the devbot PATH and fails when missing" {
  run grep -q '_ensure_md_search_on_path' "${MODULE_DIR}/install.sh"
  assert_success
  run grep -q 'ln -sf' "${MODULE_DIR}/install.sh"
  assert_success
  run grep -q 'not on PATH' "${MODULE_DIR}/install.sh"
  assert_success
}

@test "update.sh links the Bun global bin onto the devbot PATH" {
  run grep -q '_ensure_md_search_on_path' "${MODULE_DIR}/update.sh"
  assert_success
  run grep -q 'ln -sf' "${MODULE_DIR}/update.sh"
  assert_success
  run grep -q 'not on PATH' "${MODULE_DIR}/update.sh"
  assert_success
}

@test "pre.sh provisions the Bun runtime through the shared helper" {
  run grep -q '_devbot_ensure_bun' "${MODULE_DIR}/pre.sh"
  assert_success
  run grep -q 'https://bun.sh' "${MODULE_DIR}/pre.sh"
  assert_success
}

@test "update.sh self-heals a missing binary and uses bun add -g" {
  run grep -q 'bun add -g md-search' "${MODULE_DIR}/update.sh"
  assert_success
  run grep -q 'not installed' "${MODULE_DIR}/update.sh"
  assert_success
}

@test "init.sh builds via the shared builder and sweeps a legacy .md-search" {
  run grep -q '_devbot_md_search_build' "${MODULE_DIR}/init.sh"
  assert_success
  run grep -q '\.md-search' "${MODULE_DIR}/init.sh"
  assert_success
  run grep -q 'DEVBOT - md-search' "${MODULE_DIR}/init.sh"
  assert_success
  run grep -q '_remove_gitignore_section' "${MODULE_DIR}/init.sh"
  assert_success
}

# ── Docs and skill ────────────────────────────────────────────────────────────

@test "docs.md declares the module capability manifest" {
  run python3 - "${MODULE_DIR}/docs.md" <<'PY'
import sys
text = open(sys.argv[1]).read()
assert text.startswith("---\n")
front = text.split("---\n", 2)[1]
assert 'title: "md-search"' in front
assert 'skills: ["md-search"]' in front
PY
  assert_success
}

@test "the skill is named devbot:md-search and routes recall through search-memories" {
  local skill="${MODULE_DIR}/skills/SKILL.md"
  [ -f "${skill}" ]
  run grep -q '^name: devbot:md-search' "${skill}"
  assert_success
  run grep -q 'search-memories' "${skill}"
  assert_success
  run grep -q 'default' "${skill}"
  assert_success
  run grep -q 'storage/\.md-search/projects/<project>\.db' "${skill}"
  assert_success
  run grep -q 'storage/\.md-search/index\.db' "${skill}"
  assert_success
}
