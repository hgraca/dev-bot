#!/usr/bin/env bats
# =============================================================================
# src/agentic/codebase-index/tests/codebase-index_tests.bats
# The facade: one vocabulary over swappable engines. These assert the surface an
# agent depends on — the tools that exist, the metadata each declares, and the
# engine-agnostic answers (including the unsupported envelope). The verb→engine
# mapping itself is covered by tools/test_codebase_index.py.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  MODULE_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
  TOOLS="${MODULE_DIR}/tools"
  SANDBOX="$(mktemp -d)"
  export DEV_BOT_ROOT="${SANDBOX}"
  export CODEBASE_MEMORY_MCP_URL="http://127.0.0.1:9/mcp"
  export CODEBASE_INDEX_CBI="true"
}

teardown() {
  rm -rf "${SANDBOX}"
}

_global() { printf '%s\n' "$1" > "${SANDBOX}/.devbot.global.jsonc"; }

@test "the module declares no MCP server of its own (memory's facade pattern)" {
  [ ! -e "${MODULE_DIR}/mcp.json" ]
}

@test "the module ships the facade skill under the shared slot name" {
  run head -2 "${MODULE_DIR}/skills/SKILL.md"
  assert_success
  assert_output --partial "name: devbot:codebase-index"
}

@test "every verb in the docs has a tool shim" {
  local verb
  for verb in reindex-codebase search-codebase read-codebase-symbol \
    trace-codebase-calls report-codebase-status detect-codebase-changes \
    summarize-codebase-architecture query-codebase-graph; do
    [ -x "${TOOLS}/${verb}.mcp.sh" ] || {
      echo "missing shim for ${verb}" >&2
      return 1
    }
  done
}

@test "each shim declares mcp-meta naming itself and taking an args array" {
  local shim name meta
  for shim in "${TOOLS}"/*.mcp.sh; do
    name="$(basename "${shim}" .mcp.sh)"
    meta="$(bash "${shim}" mcp-meta)"
    printf '%s' "${meta}" | python3 -c '
import json, sys
payload = json.load(sys.stdin)
assert payload["name"] == sys.argv[1], payload["name"]
props = payload["parameters"]["properties"]
assert list(props) == ["args"], list(props)
assert payload["parameters"]["required"] == ["args"]
' "${name}"
  done
}

@test "the docs front matter lists every shim as a tool" {
  local verb checked=0
  while IFS= read -r verb; do
    grep -q "\"${verb}\"" "${MODULE_DIR}/docs.md" || {
      echo "docs.md does not list ${verb}" >&2
      return 1
    }
    checked=$((checked + 1))
  done < <(ls "${TOOLS}"/*.mcp.sh | xargs -n1 basename | sed 's/\.mcp\.sh$//')
  # A loop that checked nothing would pass vacuously.
  (( checked == 8 )) || { echo "checked ${checked} shims, expected 8" >&2; return 1; }
}

@test "a verb the selected engine lacks answers the unsupported envelope" {
  _global '{"codebase_index_provider": "opencodebase-index"}'

  run bash "${TOOLS}/summarize-codebase-architecture.mcp.sh"
  assert_success
  assert_output --partial '"status": "unsupported"'
  assert_output --partial '"verb": "summarize-codebase-architecture"'
  assert_output --partial '"provider": "opencodebase-index"'
}

@test "the graph verb is unsupported on the embeddings engine too" {
  _global '{"codebase_index_provider": "opencodebase-index"}'

  run bash "${TOOLS}/query-codebase-graph.mcp.sh" "MATCH (n) RETURN n"
  assert_success
  assert_output --partial '"status": "unsupported"'
}

@test "the pre-1.26 provider alias selects the embeddings engine" {
  _global '{"codebase_index_provider": "codebase-index"}'

  run bash "${TOOLS}/summarize-codebase-architecture.mcp.sh"
  assert_success
  assert_output --partial '"provider": "opencodebase-index"'
}

@test "a supported verb reaches the selected engine" {
  _global '{"codebase_index_provider": "opencodebase-index"}'

  run bash "${TOOLS}/search-codebase.mcp.sh" "retry policy" --limit 3
  assert_success
}

@test "an unreachable gateway is an error, never an empty answer" {
  _global '{"codebase_index_provider": "codebase-memory"}'

  run bash "${TOOLS}/report-codebase-status.mcp.sh"
  assert_failure 1
  assert_output --partial "ERROR: gateway unreachable"
}

@test "--project takes a registered project name" {
  # Nested under projects/ so no relative directory of that name can answer,
  # and the engine stub echoes the --project path it was actually handed.
  local sibling="${SANDBOX}/projects/sibling"
  mkdir -p "${sibling}"
  local real
  real="$(cd "${sibling}" && pwd -P)"
  local stub="${SANDBOX}/cbi-stub.sh"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*"\n' > "${stub}"
  chmod +x "${stub}"
  _global "{\"codebase_index_provider\": \"opencodebase-index\", \"projects\": [\"${sibling}\"]}"

  run env CODEBASE_INDEX_CBI="${stub}" \
    bash "${TOOLS}/search-codebase.mcp.sh" "retry policy" --project sibling
  assert_success
  assert_output --partial "--project ${real}"

  run env CODEBASE_INDEX_CBI="${stub}" \
    bash "${TOOLS}/search-codebase.mcp.sh" "retry policy" --project nosuchproject
  assert_failure 2
  assert_output --partial "no registered project name"
}

@test "the dispatcher runs without a config at all (defaults to the graph engine)" {
  run python3 "${TOOLS}/codebase-index.py" report-codebase-status \
    --project "${SANDBOX}"
  assert_failure 1
  assert_output --partial "gateway unreachable"
}
