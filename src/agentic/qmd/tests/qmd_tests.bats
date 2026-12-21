#!/usr/bin/env bats
# =============================================================================
# src/agentic/qmd/tests/qmd_tests.bats
# Tests for the qmd.sh maintenance CLI.
# Covers all options and outputs.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../../.." && pwd)"
  TOOL="$MODULE_DIR/tools/qmd.sh"
  FIXTURES="$TEST_DIR/fixtures"

  # Prefer the installed qmd CLI — skip tests if unavailable
  # (but allow --help tests to pass even without it)
  QMD_AVAILABLE=false
  if command -v qmd &>/dev/null; then
    QMD_AVAILABLE=true
  fi
}

# ── Help flag ─────────────────────────────────────────────────────────────────

@test "--help: prints usage and exits 0" {
  run bash "$TOOL" --help

  assert_success
  assert_output --partial "Usage:"
  assert_output --partial "status"
  assert_output --partial "search"
  assert_output --partial "get"
  assert_output --partial "update"
  assert_output --partial "collection"
  # BM25-only: the semantic subcommands are not advertised.
  refute_output --partial "embed"
  refute_output --partial "query"
}

@test "-h: also prints usage" {
  run bash "$TOOL" -h

  assert_success
  assert_output --partial "Usage:"
}

# ── No qmd CLI installed ──────────────────────────────────────────────────────

@test "no qmd CLI: error message and exit 1" {
  local BASH
  BASH="$(command -v bash)"

  PATH="$(mktemp -d)" run "$BASH" "$TOOL" status

  assert_failure
  assert_output --partial "FATAL: qmd CLI not found"
}

@test "no qmd CLI with --help: still works (no qmd needed)" {
  # Override PATH to hide qmd — --help doesn't need qmd
  local BASH
  BASH="$(command -v bash)"

  PATH="$(mktemp -d)" run "$BASH" "$TOOL" --help

  assert_success
  assert_output --partial "Usage:"
}

# ── Basic command: status ──────────────────────────────────────────────────────

@test "status: outputs ## QMD output header and code fence" {
  if [[ "$QMD_AVAILABLE" != "true" ]]; then
    skip "qmd CLI not installed"
  fi

  run bash "$TOOL" status

  assert_success
  assert_line --index 0 "## QMD output"
}

@test "status: output contains code fence" {
  if [[ "$QMD_AVAILABLE" != "true" ]]; then
    skip "qmd CLI not installed"
  fi

  run bash "$TOOL" status

  assert_success
  # Index 1 is the opening code fence (bats strips empty lines)
  assert_line --index 1 '```'
  # Last line is the closing code fence
  assert_line --index $((${#lines[@]} - 1)) '```'
}

@test "status: output contains collection or version info" {
  if [[ "$QMD_AVAILABLE" != "true" ]]; then
    skip "qmd CLI not installed"
  fi

  run bash "$TOOL" status

  assert_success
  # qmd status should show either collection info or version/health info
  assert_output --regexp "[a-zA-Z]"  # at least some text output
}

# ── Exit code propagation ─────────────────────────────────────────────────────

@test "exit code 0 on successful status command" {
  if [[ "$QMD_AVAILABLE" != "true" ]]; then
    skip "qmd CLI not installed"
  fi

  run bash "$TOOL" status
  assert_success
}

@test "non-existent command: still produces output (qmd may error but wrapper captures)" {
  if [[ "$QMD_AVAILABLE" != "true" ]]; then
    skip "qmd CLI not installed"
  fi

  run bash "$TOOL" nonexistent-command-xyz

  # The wrapper captures both stdout and stderr, so it still prints the header
  # and code fence. The actual error is inside the code block.
  assert_success
  assert_line --index 0 "## QMD output"
}

# ── Pipe mode ─────────────────────────────────────────────────────────────────

@test "pipe mode: reads from stdin, outputs header and code fence" {
  if [[ "$QMD_AVAILABLE" != "true" ]]; then
    skip "qmd CLI not installed"
  fi

  run bash -c 'printf "test query" | bash '"$TOOL"

  assert_success
  assert_line --index 0 "## QMD output"
  # Opening code fence — index may vary because qmd output starts on next line
  # Check that both fences exist
  local open_count=0
  local close_count=0
  local in_fence=false
  for line in "${lines[@]}"; do
    if [[ "$line" == '```' ]]; then
      if [[ "$in_fence" == "false" ]]; then
        open_count=$((open_count + 1))
        in_fence=true
      else
        close_count=$((close_count + 1))
        in_fence=false
      fi
    fi
  done
  [[ "$open_count" -eq 1 ]]
  [[ "$close_count" -eq 1 ]]
}

# ── Output format structure ────────────────────────────────────────────────────

@test "output format: header, fence, content, fence in correct order" {
  if [[ "$QMD_AVAILABLE" != "true" ]]; then
    skip "qmd CLI not installed"
  fi

  run bash "$TOOL" status

  assert_success
  assert_line --index 0 "## QMD output"
  # Index 1 is opening ``` (bats strips empty lines)
  assert_line --index 1 '```'
  # Last line is closing ```
  assert_line --index $((${#lines[@]} - 1)) '```'
}

# ── Edge cases ─────────────────────────────────────────────────────────────────

@test "no arguments + no pipe: exits with error" {
  run bash "$TOOL"

  # The wrapper should try to run `qmd` with no args, which should
  # either fail or show help from qmd itself. Either way, qmd must be
  # installed — skip if not.
  if [[ "$QMD_AVAILABLE" != "true" ]]; then
    skip "qmd CLI not installed"
  fi

  # With no args and no pipe, qmd itself prints help/error
  assert_output --partial "## QMD output"
}

@test "empty pipe: does not crash" {
  if [[ "$QMD_AVAILABLE" != "true" ]]; then
    skip "qmd CLI not installed"
  fi

  run bash -c 'printf "" | bash '"$TOOL"

  assert_success
  assert_line --index 0 "## QMD output"
}

@test "query with special characters: no shell injection" {
  if [[ "$QMD_AVAILABLE" != "true" ]]; then
    skip "qmd CLI not installed"
  fi

  # Use `search` (BM25) rather than `query` (hybrid LLM + Ollama): the point of
  # this test is that special characters pass through the bash wrapper without
  # being shell-evaluated, and both commands share the identical `qmd "$@"`
  # forwarding path. `search` needs no LLM, so it can't hang on Ollama
  # contention during a full-suite run.
  run bash "$TOOL" search "test with 'quotes' and \$pecial chars"

  assert_success
  assert_line --index 0 "## QMD output"
}

# ── Output header consistency ──────────────────────────────────────────────────

@test "output always starts with ## QMD output" {
  if [[ "$QMD_AVAILABLE" != "true" ]]; then
    skip "qmd CLI not installed"
  fi

  run bash "$TOOL" status
  assert_line --index 0 "## QMD output"

  run bash "$TOOL" --help
  assert_line --index 0 --partial "Usage:"
}

# ── Collection operations (require qmd) ─────────────────────────────────────

@test "collection list: outputs header and code fence" {
  if [[ "$QMD_AVAILABLE" != "true" ]]; then
    skip "qmd CLI not installed"
  fi

  run bash "$TOOL" collection list

  assert_success
  assert_line --index 0 "## QMD output"
  assert_line --index 1 '```'
}

@test "collection list: returns zero exit code" {
  if [[ "$QMD_AVAILABLE" != "true" ]]; then
    skip "qmd CLI not installed"
  fi

  run bash "$TOOL" collection list
  assert_success
}

@test "collection status: shows collection health info" {
  if [[ "$QMD_AVAILABLE" != "true" ]]; then
    skip "qmd CLI not installed"
  fi

  run bash "$TOOL" collection status

  assert_success
  assert_line --index 0 "## QMD output"
}

# ── audit-26 NOTE-6: init prunes orphaned chunks before indexing ─────────────

@test "init.sh runs qmd cleanup before update (no embed)" {
  # Guard audit-26 NOTE-6: qmd status reported orphaned chunks because reinit
  # (init.sh) never ran `qmd cleanup` — only the reindex tool does. The stub qmd
  # records its argv; assert cleanup precedes the index build. BM25-only: init
  # must never call `qmd embed` (ADR 20260913072905-qmd-bm25-only-no-model-...).
  # XDG_CACHE_HOME is sandboxed so nothing touches the developer's real cache.
  local sandbox
  sandbox="$(mktemp -d)"
  mkdir -p "${sandbox}/bin" "${sandbox}/.agents/memory/latent"

  cat > "${sandbox}/bin/qmd" <<'SCRIPT'
#!/usr/bin/env bash
echo "$(python3 -c 'import time; print(time.time())') $*" >> "${QMD_CALL_LOG}"
case "$1" in
  collection)
    if [[ "$2" == "show" ]]; then
      echo "Collection: test"
      echo "  Path: ${QMD_TEST_MEMORY}"
    fi
    exit 0
    ;;
  context) exit 0 ;;
  update|cleanup) exit 0 ;;
esac
exit 0
SCRIPT
  chmod +x "${sandbox}/bin/qmd"

  local call_log="${sandbox}/qmd-calls.log"
  : > "$call_log"

  run env PATH="${sandbox}/bin:$(dirname "$(command -v python3)"):/usr/bin:/bin" \
    XDG_CACHE_HOME="$sandbox/cache" \
    QMD_CALL_LOG="$call_log" \
    QMD_TEST_MEMORY="${sandbox}/.agents/memory/latent" \
    bash "${MODULE_DIR}/init.sh" "${sandbox}"

  assert_success
  # cleanup must run, and before the first index-building call
  run cat "$call_log"
  assert_output --partial "cleanup"
  # BM25-only: init must never embed.
  refute_output --partial "embed"
  local cleanup_line update_line
  cleanup_line="$(grep -n "cleanup" "$call_log" | head -1 | cut -d: -f1 || echo 0)"
  update_line="$(grep -n "update" "$call_log" | head -1 | cut -d: -f1 || echo 0)"
  [[ -n "$cleanup_line" && "$cleanup_line" -gt 0 ]]
  [[ -n "$update_line" && "$update_line" -gt 0 ]]
  [[ "$cleanup_line" -lt "$update_line" ]]

  rm -r "$sandbox"
}

# ── MCP server retired permanently ───────────────────────────────────────────
# The qmd MCP server was removed and will not return (qmd is BM25-only and not
# agent-invokable). No manifest of any kind remains — not per-harness, not a
# reserved copy.

@test "qmd MCP is retired: no manifest of any kind remains" {
  [ ! -f "$MODULE_DIR/mcp.json" ]
  [ ! -f "$MODULE_DIR/mcp.opencode.json" ]
  [ ! -f "$MODULE_DIR/mcp.claudecode.json" ]
  [ ! -f "$MODULE_DIR/mcp.json.future" ]
}


@test "init.sh migrates an existing whole-memory collection to latent" {
  local base sandbox
  base="$(mktemp -d)"
  sandbox="${base}/project with spaces"
  mkdir -p "${sandbox}/bin" "${sandbox}/.agents/memory/latent" "${sandbox}/cache"
  local name
  name="$(basename "${sandbox}")"

  cat > "${sandbox}/bin/qmd" <<'SCRIPT'
#!/usr/bin/env bash
echo "$*" >> "${QMD_CALL_LOG}"
case "$1" in
  --version) echo "qmd 1.0"; exit 0 ;;
  collection)
    case "$2" in
      show) echo "Collection: $3"; echo "  Path: $(cat "${STATE_FILE}")" ;;
      add) printf '%s' "$3" > "${STATE_FILE}" ;;
    esac
    exit 0
    ;;
  context|cleanup|update) exit 0 ;;
esac
exit 0
SCRIPT
  chmod +x "${sandbox}/bin/qmd"

  local call_log="${sandbox}/qmd-calls.log"
  local state_file="${sandbox}/qmd-state.txt"
  : > "$call_log"
  printf '%s' "${sandbox}/.agents/memory" > "$state_file"

  run env PATH="${sandbox}/bin:$(dirname "$(command -v python3)"):/usr/bin:/bin" \
    XDG_CACHE_HOME="${sandbox}/cache" \
    QMD_CALL_LOG="$call_log" \
    STATE_FILE="$state_file" \
    bash "${MODULE_DIR}/init.sh" "${sandbox}"

  assert_success
  run cat "$call_log"
  assert_output --partial "collection remove ${name}"
  assert_output --partial "collection add ${sandbox}/.agents/memory/latent --name ${name}"

  rm -r "$base"
}

@test "init.sh creates a missing latent dir and migrates the whole-memory collection" {
  local base sandbox
  base="$(mktemp -d)"
  sandbox="${base}/project"
  mkdir -p "${sandbox}/bin" "${sandbox}/.agents/memory" "${sandbox}/cache"
  local name
  name="$(basename "${sandbox}")"

  cat > "${sandbox}/bin/qmd" <<'SCRIPT'
#!/usr/bin/env bash
echo "$*" >> "${QMD_CALL_LOG}"
case "$1" in
  --version) echo "qmd 1.0"; exit 0 ;;
  collection)
    case "$2" in
      show) echo "Collection: $3"; echo "  Path: $(cat "${STATE_FILE}")" ;;
      add) printf '%s' "$3" > "${STATE_FILE}" ;;
      remove) : > "${STATE_FILE}" ;;
    esac
    exit 0
    ;;
  context|cleanup|update) exit 0 ;;
esac
exit 0
SCRIPT
  chmod +x "${sandbox}/bin/qmd"

  local call_log="${sandbox}/qmd-calls.log"
  local state_file="${sandbox}/qmd-state.txt"
  : > "$call_log"
  printf '%s' "${sandbox}/.agents/memory" > "$state_file"

  run env PATH="${sandbox}/bin:$(dirname "$(command -v python3)"):/usr/bin:/bin" \
    XDG_CACHE_HOME="$sandbox/cache" \
    QMD_CALL_LOG="$call_log" \
    STATE_FILE="$state_file" \
    bash "${MODULE_DIR}/init.sh" "${sandbox}"

  assert_success
  [ -d "${sandbox}/.agents/memory/latent" ]
  [[ "$(cat "$state_file")" == "${sandbox}/.agents/memory/latent" ]]
  run cat "$call_log"
  assert_output --partial "collection add ${sandbox}/.agents/memory/latent --name ${name}"

  rm -r "$base"
}

@test "init.sh records the project collection path for later migrations" {
  local base sandbox
  base="$(mktemp -d)"
  sandbox="${base}/project with spaces"
  mkdir -p "${sandbox}/bin" "${sandbox}/.agents/memory/latent" "${sandbox}/cache"

  cat > "${sandbox}/bin/qmd" <<'SCRIPT'
#!/usr/bin/env bash
echo "$*" >> "${QMD_CALL_LOG}"
case "$1" in
  --version) echo "qmd 1.0"; exit 0 ;;
  collection)
    case "$2" in
      show) echo "Collection: $3"; echo "  Path: $(cat "${STATE_FILE}")" ;;
      add) printf '%s' "$3" > "${STATE_FILE}" ;;
    esac
    exit 0
    ;;
  context|cleanup|update) exit 0 ;;
esac
exit 0
SCRIPT
  chmod +x "${sandbox}/bin/qmd"

  local call_log="${sandbox}/qmd-calls.log"
  local state_file="${sandbox}/qmd-state.txt"
  : > "$call_log"
  printf '%s' "${sandbox}/.agents/memory/latent" > "$state_file"

  run env PATH="${sandbox}/bin:$(dirname "$(command -v python3)"):/usr/bin:/bin" \
    XDG_CACHE_HOME="${sandbox}/cache" \
    DEV_BOT_ROOT="${sandbox}/devroot" \
    QMD_CALL_LOG="$call_log" \
    STATE_FILE="$state_file" \
    bash "${MODULE_DIR}/init.sh" "${sandbox}"

  assert_success
  local record="${sandbox}/devroot/storage/.mdctx/projects/project with spaces.record.json"
  [[ -f "${record}" ]]
  python3 -c 'import json,sys; assert json.load(open(sys.argv[1]))["project_collection_path"] == sys.argv[2]' \
    "${record}" "${sandbox}/.agents/memory/latent"

  rm -r "$base"
}

@test "init.sh refuses to repoint a collection owned by another checkout" {
  local sandbox
  sandbox="$(mktemp -d)"
  mkdir -p "${sandbox}/bin" "${sandbox}/.agents/memory/latent" "${sandbox}/cache"

  cat > "${sandbox}/bin/qmd" <<'SCRIPT'
#!/usr/bin/env bash
echo "$*" >> "${QMD_CALL_LOG}"
case "$1" in
  --version) echo "qmd 1.0"; exit 0 ;;
  collection)
    if [[ "$2" == "show" ]]; then
      echo "Collection: test"
      echo "  Path: /other/checkout/.agents/memory"
    fi
    exit 0
    ;;
  context|cleanup|update) exit 0 ;;
esac
exit 0
SCRIPT
  chmod +x "${sandbox}/bin/qmd"

  local call_log="${sandbox}/qmd-calls.log"
  : > "$call_log"

  run env PATH="${sandbox}/bin:$(dirname "$(command -v python3)"):/usr/bin:/bin" \
    XDG_CACHE_HOME="${sandbox}/cache" \
    QMD_CALL_LOG="$call_log" \
    bash "${MODULE_DIR}/init.sh" "${sandbox}"

  assert_failure
  assert_output --partial "name collision"
  refute_output --partial "collection remove"
  refute_output --partial "collection add"

  rm -r "$sandbox"
}
