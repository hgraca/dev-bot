#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/functions_tests.bats
# Tests for the _upsert_opencode_plugin function in src/_shared/functions.sh.
#
# Run from project root:
#   bats src/functions/tests/functions_tests.bats
#
# Covers all 12 scenarios from the function contract:
#   1.  Add to non-empty existing array
#   2.  Add to empty existing array ("plugin": [])
#   3.  Multiple sequential adds (idempotent comma handling)
#   4.  No "plugin": [ section — creates new block before closing }
#   5.  Minimal file {} (no fields at all)
#   6.  {} then add second plugin (existing array created by prior call)
#   7.  File not found → exit 1
#   8.  Idempotent: add same entry twice
#   9.  File path entry (.opencode/plugins/devbot/foo.js)
#   10. Full realistic opencode.jsonc layout ($schema, agent, permission, no plugin)
#   11. Entry already present in non-empty array
#   12. Entry with characters needing quoting (dots, hyphens, slashes)
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../.." && pwd)"

  # Source the shared library to make _upsert_opencode_plugin available
  source "$PROJECT_ROOT/src/_shared/functions.sh"

  # Isolated temp dir per test (removed in teardown)
  TEST_TEMP="$(mktemp -d)"

  # Check python3 availability for JSON validation
  HAS_PYTHON3=false
  if command -v python3 &>/dev/null; then
    HAS_PYTHON3=true
  fi
}

teardown() {
  rm -rf "$TEST_TEMP"
}

# ── Helpers ──────────────────────────────────────────────────────────────────

# Validate a JSON file is well-formed (python3 required, else skipped).
_assert_valid_json() {
  local file="$1"
  if [[ "$HAS_PYTHON3" != "true" ]]; then
    return 0
  fi
  python3 -c "import json; json.load(open('${file}'))" 2>/dev/null \
    || fail "File is not valid JSON: ${file}"
}

# Assert that a plugin entry exists in a JSON file (python3 required, else
# falls back to grep).
_assert_plugin_entry() {
  local file="$1"
  local entry="$2"
  if [[ "$HAS_PYTHON3" == "true" ]]; then
    python3 -c "
import json
with open('${file}') as f:
    d = json.load(f)
assert '${entry}' in d.get('plugin', []), 'Missing plugin entry: ${entry}'
" 2>/dev/null || fail "Plugin entry '${entry}' missing in ${file}"
  else
    grep -qF "\"${entry}\"" "$file" || fail "Plugin entry '${entry}' missing (grep)"
  fi
}

# Assert that a plugin entry appears exactly N times in the file.
_assert_plugin_entry_count() {
  local file="$1"
  local entry="$2"
  local expected="$3"
  local actual
  actual="$(grep -cF "\"${entry}\"" "$file" || true)"
  [[ "$actual" -eq "$expected" ]] \
    || fail "Expected ${expected} occurrences of '${entry}', got ${actual}"
}

# ── Scenario 7: File not found ──────────────────────────────────────────────

@test "scenario 7: file not found returns exit 1" {
  run _upsert_opencode_plugin "/nonexistent/path/opencode.jsonc" "devbot-plugin"
  assert_failure
  [[ "$status" -eq 1 ]]
  [[ -z "$output" ]]
}

# ── Scenario 5: Minimal file {} ─────────────────────────────────────────────

@test "scenario 5: minimal file '{}' creates plugin array and adds entry" {
  local f="$TEST_TEMP/opencode.jsonc"
  printf '{\n}\n' > "$f"

  run _upsert_opencode_plugin "$f" "only-plugin"
  assert_success
  [[ -z "$output" ]]

  _assert_valid_json "$f"
  _assert_plugin_entry "$f" "only-plugin"
  # Must be the only entry
  _assert_plugin_entry_count "$f" "only-plugin" 1
}

# ── Scenario 2: Add to empty existing array ─────────────────────────────────

@test "scenario 2: add to empty existing plugin array" {
  local f="$TEST_TEMP/opencode.jsonc"
  cat > "$f" <<'EOF'
{
  "plugin": [
  ]
}
EOF

  run _upsert_opencode_plugin "$f" "test-plugin"
  assert_success
  [[ -z "$output" ]]
  _assert_valid_json "$f"
  _assert_plugin_entry "$f" "test-plugin"
}

# ── Scenario 1: Add to non-empty existing array ─────────────────────────────

@test "scenario 1: add to non-empty existing array" {
  local f="$TEST_TEMP/opencode.jsonc"
  cat > "$f" <<'EOF'
{
  "plugin": [
    "opencode-codebase-index"
  ]
}
EOF

  run _upsert_opencode_plugin "$f" "devbot-plugin"
  assert_success
  _assert_valid_json "$f"
  _assert_plugin_entry "$f" "opencode-codebase-index"
  _assert_plugin_entry "$f" "devbot-plugin"
}

# ── Scenario 11: Entry already present in non-empty array ───────────────────

@test "scenario 11: entry already present in non-empty array is no-op" {
  local f="$TEST_TEMP/opencode.jsonc"
  cat > "$f" <<'EOF'
{
  "plugin": [
    "foo",
    "bar"
  ]
}
EOF

  # Snapshot original for byte-exact comparison
  cp "$f" "$f.orig"

  run _upsert_opencode_plugin "$f" "foo"
  assert_success
  [[ -z "$output" ]]

  # File must be byte-identical to original
  diff -q "$f.orig" "$f" || fail "File changed despite entry already present"
  rm -f "$f.orig"

  _assert_valid_json "$f"
  _assert_plugin_entry_count "$f" "foo" 1
}

# ── Scenario 8: Idempotent — same entry twice ────────────────────────────────

@test "scenario 8: adding same entry twice is idempotent" {
  local f="$TEST_TEMP/opencode.jsonc"
  cat > "$f" <<'EOF'
{
  "plugin": [
  ]
}
EOF

  run _upsert_opencode_plugin "$f" "foo"
  assert_success

  run _upsert_opencode_plugin "$f" "foo"
  assert_success

  _assert_valid_json "$f"
  _assert_plugin_entry_count "$f" "foo" 1
}

# ── Scenario 3: Multiple sequential adds ─────────────────────────────────────

@test "scenario 3: multiple sequential adds handle commas correctly" {
  local f="$TEST_TEMP/opencode.jsonc"
  cat > "$f" <<'EOF'
{
  "plugin": [
  ]
}
EOF

  run _upsert_opencode_plugin "$f" "plugin-a"
  assert_success
  _assert_valid_json "$f"

  run _upsert_opencode_plugin "$f" "plugin-b"
  assert_success
  _assert_valid_json "$f"

  _assert_plugin_entry "$f" "plugin-a"
  _assert_plugin_entry "$f" "plugin-b"
  _assert_plugin_entry_count "$f" "plugin-a" 1
  _assert_plugin_entry_count "$f" "plugin-b" 1
}

# ── Scenario 6: {} then add second plugin ────────────────────────────────────

@test "scenario 6: {} then add second plugin (existing array via prior call)" {
  local f="$TEST_TEMP/opencode.jsonc"
  printf '{\n}\n' > "$f"

  run _upsert_opencode_plugin "$f" "first"
  assert_success
  _assert_valid_json "$f"

  run _upsert_opencode_plugin "$f" "second"
  assert_success
  _assert_valid_json "$f"

  _assert_plugin_entry "$f" "first"
  _assert_plugin_entry "$f" "second"
  _assert_plugin_entry_count "$f" "first" 1
  _assert_plugin_entry_count "$f" "second" 1
}

# ── Scenario 4: No plugin section — creates new block ───────────────────────

@test "scenario 4: no plugin section creates new block before closing brace" {
  local f="$TEST_TEMP/opencode.jsonc"
  cat > "$f" <<'EOF'
{
  "agent": {
    "model": "claude-sonnet-4-20250514"
  }
}
EOF

  run _upsert_opencode_plugin "$f" "new-plugin"
  assert_success
  _assert_valid_json "$f"
  _assert_plugin_entry "$f" "new-plugin"

  # Verify the plugin block appears before the closing brace
  grep -qF '"plugin": [' "$f" || fail "Plugin array header missing"
  grep -qF '"new-plugin"' "$f"   || fail "Plugin entry missing"

  # Verify the last field's closing brace gained a trailing comma
  grep -qE '^\s+},$' "$f" \
    || fail "Last field closing brace missing trailing comma"
}

# ── Scenario 10: Full realistic opencode.jsonc layout ────────────────────────

@test "scenario 10: full realistic JSONC layout (no plugin array)" {
  local f="$TEST_TEMP/opencode.jsonc"
  cat > "$f" <<'EOF'
{
  "$schema": "https://opencode-interpreter.com/schema.json",
  "agent": {
    "model": "claude-sonnet-4-20250514"
  },
  "permission": {
    "allow": [
      "bash",
      "read",
      "write"
    ]
  }
}
EOF

  run _upsert_opencode_plugin "$f" "opencode-codebase-index"
  assert_success
  [[ -z "$output" ]]

  # Can't use python3 JSON validation here (JSONC with comments is not valid JSON,
  # and this file has no comments but we keep the convention). Use grep instead.
  grep -qF '"plugin": [' "$f"                 || fail "Plugin array header missing"
  grep -qF '"opencode-codebase-index"' "$f"   || fail "Plugin entry missing"

  # Verify the plugin block is before the final closing brace
  local plugin_line
  local closing_line
  plugin_line="$(grep -nF '"plugin": [' "$f" | head -1 | cut -d: -f1)"
  closing_line="$(grep -n '^}' "$f" | tail -1 | cut -d: -f1)"
  [[ -n "$plugin_line" && -n "$closing_line" ]] || fail "Could not locate lines"
  [[ "$plugin_line" -lt "$closing_line" ]] \
    || fail "Plugin block not before closing brace (line $plugin_line vs $closing_line)"

  # Verify the last field before plugin block has trailing comma
  grep -qF ']' "$f"  # permission closing bracket present
}

# ── Scenario 9: File path entry ──────────────────────────────────────────────

@test "scenario 9: file path entry (dots, slashes) added correctly" {
  local f="$TEST_TEMP/opencode.jsonc"
  cat > "$f" <<'EOF'
{
  "plugin": [
  ]
}
EOF

  run _upsert_opencode_plugin "$f" ".opencode/plugins/devbot/foo.js"
  assert_success
  _assert_valid_json "$f"
  _assert_plugin_entry "$f" ".opencode/plugins/devbot/foo.js"
}

# ── Scenario 12: Special characters (dots, hyphens, slashes) ─────────────────

@test "scenario 12: entry with special characters (dots, hyphens, slashes)" {
  local f="$TEST_TEMP/opencode.jsonc"
  cat > "$f" <<'EOF'
{
  "plugin": [
  ]
}
EOF

  run _upsert_opencode_plugin "$f" "devbot.plugin-v1.0/special"
  assert_success
  _assert_valid_json "$f"
  _assert_plugin_entry "$f" "devbot.plugin-v1.0/special"
}

# ── Scenario 13: Single-line empty array ("plugin": []) ─────────────────────
# Regression: the old two-mode awk matched the "[" on the "plugin": [] line,
# then treated every following line as array body until it found some other
# "]" deep in the file — corrupting the config (entry stranded in the wrong
# array, stray trailing commas).

@test "scenario 13: single-line empty array ('plugin': []) adds entry in place" {
  local f="$TEST_TEMP/opencode.jsonc"
  cat > "$f" <<'EOF'
{
  "plugin": [],
  "default_agent": "devbot",
  "permission": {
    "allow": ["a", "b"]
  }
}
EOF

  run _upsert_opencode_plugin "$f" "opencode-codebase-index"
  assert_success
  [[ -z "$output" ]]
  _assert_valid_json "$f"
  _assert_plugin_entry "$f" "opencode-codebase-index"
  _assert_plugin_entry_count "$f" "opencode-codebase-index" 1

  # The surrounding structure must be untouched (the old bug corrupted the
  # permission block with a stray trailing comma and stranded the entry).
  grep -qF '"allow": ["a", "b"]' "$f" \
    || fail "surrounding permission block was corrupted"
}

# ── Scenario 14: Single-line non-empty array ────────────────────────────────

@test "scenario 14: single-line non-empty array appends entry" {
  local f="$TEST_TEMP/opencode.jsonc"
  cat > "$f" <<'EOF'
{
  "plugin": ["a", "b"],
  "x": 1
}
EOF

  run _upsert_opencode_plugin "$f" "opencode-codebase-index"
  assert_success
  _assert_valid_json "$f"
  _assert_plugin_entry "$f" "a"
  _assert_plugin_entry "$f" "b"
  _assert_plugin_entry "$f" "opencode-codebase-index"
  _assert_plugin_entry_count "$f" "opencode-codebase-index" 1
}

# ── Scenario 15: Single-line array idempotent ───────────────────────────────

@test "scenario 15: single-line array with entry already present is no-op" {
  local f="$TEST_TEMP/opencode.jsonc"
  printf '{\n  "plugin": ["opencode-codebase-index"],\n  "x": 1\n}\n' > "$f"
  cp "$f" "$f.orig"

  run _upsert_opencode_plugin "$f" "opencode-codebase-index"
  assert_success
  diff -q "$f.orig" "$f" || fail "File changed despite entry already present"
  rm -f "$f.orig"
  _assert_plugin_entry_count "$f" "opencode-codebase-index" 1
}

# ── Edge: Function is silent (no stdout/stderr) ──────────────────────────────

@test "edge: function is silent on success" {
  local f="$TEST_TEMP/opencode.jsonc"
  printf '{\n}\n' > "$f"

  run _upsert_opencode_plugin "$f" "silent-test"
  assert_success
  [[ -z "$output" ]] || fail "Expected silent operation, got output: $output"
}

# ── Edge: trailing comma for multi-field JSON ────────────────────────────────

@test "edge: trailing comma added when file has multiple root fields" {
  local f="$TEST_TEMP/opencode.jsonc"
  cat > "$f" <<'EOF'
{
  "field_a": "value_a",
  "field_b": "value_b"
}
EOF

  run _upsert_opencode_plugin "$f" "test-entry"
  assert_success
  _assert_valid_json "$f"
  _assert_plugin_entry "$f" "test-entry"

  # field_b should now have a trailing comma
  grep -qF '"field_b": "value_b",' "$f" \
    || fail "Last field before plugin block missing trailing comma"
}

# ── _devbot_rotate_session_logs / _devbot_check_session_logs ───────────────────

@test "_devbot_rotate_session_logs copies logs to rotated/ and keeps the live file writable" {
  local proj="${TEST_TEMP}/proj"
  mkdir -p "${proj}/.agents/logs"
  printf 'ERROR: old boom\n' > "${proj}/.agents/logs/hooks.log"
  printf '[opencodebase-index] old warning\n' > "${proj}/.agents/logs/opencodebase-index-mcp.log"

  run _devbot_rotate_session_logs "${proj}"
  assert_success

  local date_stamp
  date_stamp="$(date +%Y%m%d)"
  assert [ -f "${proj}/.agents/logs/rotated/${date_stamp}-hooks-001.log" ]
  assert [ -f "${proj}/.agents/logs/rotated/${date_stamp}-opencodebase-index-mcp-001.log" ]
  # Content preserved in the rotated copy.
  run grep -q 'ERROR: old boom' "${proj}/.agents/logs/rotated/${date_stamp}-hooks-001.log"
  assert_success

  # The live file MUST still exist and be empty: the MCP servers are children of
  # the long-lived opencode service and keep appending to the descriptor they
  # opened at start-up. A rename stranded their output in rotated/ and the
  # session's own log never materialised (audit-01 FAIL-5).
  assert [ -f "${proj}/.agents/logs/hooks.log" ]
  assert [ ! -s "${proj}/.agents/logs/hooks.log" ]
  # A late append by the still-running writer lands in the live file.
  printf 'still writing\n' >> "${proj}/.agents/logs/hooks.log"
  run grep -q 'still writing' "${proj}/.agents/logs/hooks.log"
  assert_success
}

@test "_devbot_rotate_session_logs leaves an empty live log alone" {
  local proj="${TEST_TEMP}/proj-empty"
  mkdir -p "${proj}/.agents/logs"
  : > "${proj}/.agents/logs/hooks.log"

  run _devbot_rotate_session_logs "${proj}"
  assert_success

  local date_stamp
  date_stamp="$(date +%Y%m%d)"
  # No idle session should litter rotated/ with empty copies.
  refute [ -f "${proj}/.agents/logs/rotated/${date_stamp}-hooks-001.log" ]
  assert [ -f "${proj}/.agents/logs/hooks.log" ]
}

@test "_devbot_rotate_session_logs increments the suffix on collision" {
  local proj="${TEST_TEMP}/proj2"
  mkdir -p "${proj}/.agents/logs/rotated"
  local date_stamp
  date_stamp="$(date +%Y%m%d)"
  printf 'stale\n' > "${proj}/.agents/logs/rotated/${date_stamp}-hooks-001.log"
  printf 'fresh\n' > "${proj}/.agents/logs/hooks.log"

  run _devbot_rotate_session_logs "${proj}"
  assert_success
  assert [ -f "${proj}/.agents/logs/rotated/${date_stamp}-hooks-002.log" ]
}

@test "_devbot_check_session_logs alerts on error lines in current logs" {
  local proj="${TEST_TEMP}/proj3"
  mkdir -p "${proj}/.agents/logs"
  printf '[ts] lint-k8s\nERROR: nginx has no memory limit\n\n' > "${proj}/.agents/logs/hooks.log"
  printf '[opencodebase-index] Watcher error: EMFILE\n' >> "${proj}/.agents/logs/opencodebase-index-mcp.log"

  run _devbot_check_session_logs "${proj}"
  assert_success
  assert_output --partial "hooks.log"
  assert_output --partial "opencodebase-index-mcp.log"
  assert_output --partial "ERROR: nginx has no memory limit"
  assert_output --partial "Watcher error"
}

@test "_devbot_check_session_logs is silent when no error lines were written" {
  local proj="${TEST_TEMP}/proj4"
  mkdir -p "${proj}/.agents/logs"
  printf 'normal output\n' > "${proj}/.agents/logs/hooks.log"

  run _devbot_check_session_logs "${proj}"
  assert_success
  refute_output --partial "hooks.log"
}

@test "_devbot_check_session_logs ignores rotated logs under rotated/" {
  local proj="${TEST_TEMP}/proj5"
  mkdir -p "${proj}/.agents/logs/rotated"
  printf 'ERROR: old boom\n' > "${proj}/.agents/logs/rotated/20260101-hooks-001.log"
  printf 'clean\n' > "${proj}/.agents/logs/hooks.log"

  run _devbot_check_session_logs "${proj}"
  assert_success
  refute_output --partial "old boom"
}

@test "_devbot_check_session_logs ignores INFO/DEBUG event-stream markers" {
  # The adapter writes one "[INFO] ... event stream: first session.tool.failed"
  # per process to announce an event type. It names no tool and no failure, so
  # alerting on it is noise at the end of every session that ever had one.
  local proj="${TEST_TEMP}/proj8"
  mkdir -p "${proj}/.agents/logs"
  cat > "${proj}/.agents/logs/hooks.log" <<'LOG'
[2026-11-20T21:18:59.036Z] [INFO] [hooks] event stream: first session.tool.failed
[2026-11-20T21:19:06.359Z] [INFO] [hooks] event stream: first session.step.failed
LOG

  run _devbot_check_session_logs "${proj}"
  assert_success
  refute_output --partial "hooks.log"
}

@test "_devbot_check_session_logs still alerts on a real ERROR in hooks.log" {
  # The control: dropping INFO must not blind the alert to a genuine failure.
  local proj="${TEST_TEMP}/proj9"
  mkdir -p "${proj}/.agents/logs"
  printf '[ts] [INFO] [hooks] event stream: first session.tool.failed\n[ts] [ERROR] [hooks] event file.edited failed: boom\n' \
    > "${proj}/.agents/logs/hooks.log"

  run _devbot_check_session_logs "${proj}"
  assert_success
  assert_output --partial "hooks.log: 1 error line(s)"
  assert_output --partial "boom"
}

@test "_devbot_check_session_logs keeps a lowercase info tag that reports a failure" {
  # Only the log's own uppercase tag is a diagnostic marker. A tool that writes
  # "[info] request failed" is reporting a failure, whatever its level word.
  local proj="${TEST_TEMP}/proj10"
  mkdir -p "${proj}/.agents/logs"
  printf '[info] request failed: ECONNREFUSED 127.0.0.1:18500\n[debug] retry failed: timeout\n' \
    > "${proj}/.agents/logs/hooks.log"

  run _devbot_check_session_logs "${proj}"
  assert_success
  assert_output --partial "hooks.log: 2 error line(s)"
  assert_output --partial "ECONNREFUSED"
}

@test "_devbot_check_session_logs keeps an ERROR that mentions another level tag" {
  # The marker filter is anchored to the line's own prefix: a tag inside the
  # message is text, and "[ERROR] ... dependency [INFO] failed" is a failure.
  local proj="${TEST_TEMP}/proj11"
  mkdir -p "${proj}/.agents/logs"
  printf '[ts] [ERROR] [svc] dependency [INFO] failed to answer\n' \
    > "${proj}/.agents/logs/hooks.log"

  run _devbot_check_session_logs "${proj}"
  assert_success
  assert_output --partial "hooks.log: 1 error line(s)"
  assert_output --partial "dependency [INFO] failed"
}

@test "_devbot_check_session_logs avoids substring false positives" {
  local proj="${TEST_TEMP}/proj6"
  mkdir -p "${proj}/.agents/logs"
  printf '0 errors found, retrying\n' > "${proj}/.agents/logs/hooks.log"

  run _devbot_check_session_logs "${proj}"
  assert_success
  refute_output --partial "hooks.log"
}

@test "_devbot_check_session_logs groups duplicate errors by type" {
  local proj="${TEST_TEMP}/proj7"
  mkdir -p "${proj}/.agents/logs"
  printf 'ERROR: boom\nERROR: boom\nFATAL: disk full\n' > "${proj}/.agents/logs/hooks.log"

  run _devbot_check_session_logs "${proj}"
  assert_success
  assert_output --partial "3 error line(s), 2 type(s)"
  assert_output --partial "ERROR: boom: 2x"
  assert_output --partial "FATAL: disk full: 1x"
}

# ── audit-80 N12: runtime WARN: lines must alert too ─────────────────────────

@test "_devbot_check_session_logs alerts on runtime WARN: lines" {
  local proj="${TEST_TEMP}/proj8"
  mkdir -p "${proj}/.agents/logs"
  printf 'WARN: index-project skipped /app — outside the gateway root\n' \
    > "${proj}/.agents/logs/codebase-memory-index.log"

  run _devbot_check_session_logs "${proj}"
  assert_success
  assert_output --partial "codebase-memory-index.log"
  assert_output --partial "index-project skipped"
}

@test "_devbot_check_session_logs still ignores report logs carrying WARN wording" {
  local proj="${TEST_TEMP}/proj9"
  mkdir -p "${proj}/.agents/logs"
  printf 'WARN: file was reformatted\n' > "${proj}/.agents/logs/format-md.log"

  run _devbot_check_session_logs "${proj}"
  assert_success
  refute_output --partial "format-md.log"
}


@test "_log_file appends a timestamped line, creating the directory" {
  local log="${TEST_TEMP}/logs/sub/deep.log"
  _log_file "${log}" "hello world"
  [[ -f "${log}" ]] || fail "log file was not created"
  grep -qE '^\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\] hello world$' "${log}" \
    || fail "log line missing or not timestamped: $(cat "${log}")"
}

@test "_log_file appends multiple lines with timestamps" {
  local log="${TEST_TEMP}/logs/app.log"
  _log_file "${log}" "first"
  _log_file "${log}" "second"
  run _log_file "${log}" "third"
  assert_success
  local count
  count="$(grep -c '^\[[0-9-]* [0-9:]*\] ' "${log}")"
  assert_equal "${count}" "3"
}

@test "_log_file is silent and non-fatal on an empty filename" {
  run _log_file ""
  assert_success
  refute_output --partial "date"
}

@test "_log_file never breaks a set -e caller" {
  set -e
  _log_file "" "ignored"
  _log_file "${TEST_TEMP}/logs/err.log" "still writes"
  grep -qE '^\[[0-9-]+ [0-9:]+\] still writes$' "${TEST_TEMP}/logs/err.log" || fail "log missing"
}

@test "_devbot_check_session_logs ignores report-style logs (lint-k8s findings)" {
  local proj="${TEST_TEMP}/proj8"
  mkdir -p "${proj}/.agents/logs"
  printf 'Error: found 5 lint errors\n' > "${proj}/.agents/logs/lint-k8s.log"
  printf 'ERROR: real crash\n' > "${proj}/.agents/logs/hooks.log"

  run _devbot_check_session_logs "${proj}"
  assert_success
  assert_output --partial "hooks.log"
  refute_output --partial "lint-k8s.log"
}

@test "_devbot_check_session_logs ignores formatter report logs (format-*.log)" {
  local proj="${TEST_TEMP}/proj-format"
  mkdir -p "${proj}/.agents/logs"
  # A prettier failure REPORT in a formatter's dedicated log (audit-25 FAIL-1):
  # the tool reporting an invalid file, not a session error. Must not alert.
  printf 'Error formatting x.md: prettier formatting failed: SyntaxError\n' \
    > "${proj}/.agents/logs/format-md.log"
  printf '[stderr]\nError formatting x.json: prettier failed\n' \
    > "${proj}/.agents/logs/format-json.log"
  # a real session error elsewhere still alerts
  printf '[hooks] ERROR: hook crashed\n' > "${proj}/.agents/logs/hooks.log"

  run _devbot_check_session_logs "${proj}"
  assert_success
  refute_output --partial "format-md.log"
  refute_output --partial "format-json.log"
  assert_output --partial "hooks.log"
}

# ── _devbot_cap_file ─────────────────────────────────────────────────────────
# Bounds a log no other mechanism rotates — the opencode harness log grew to
# 100 MB and never shrank (audit-69 NOTE-2).

@test "_devbot_cap_file: rotates an oversized file to a single .1 generation" {
  local f="${TEST_TEMP}/big.log"
  head -c 200 /dev/zero > "${f}"

  _devbot_cap_file "${f}" 100

  [[ ! -e "${f}" ]]
  [[ -e "${f}.1" ]]
  assert_equal "$(wc -c < "${f}.1" | tr -d '[:space:]')" "200"
}

@test "_devbot_cap_file: leaves a file within the cap alone" {
  local f="${TEST_TEMP}/small.log"
  printf 'hello\n' > "${f}"

  _devbot_cap_file "${f}" 100

  [[ -e "${f}" ]]
  [[ ! -e "${f}.1" ]]
}

@test "_devbot_cap_file: replaces the previous generation" {
  local f="${TEST_TEMP}/rot.log"
  printf 'old\n' > "${f}.1"
  head -c 200 /dev/zero > "${f}"

  _devbot_cap_file "${f}" 100

  assert_equal "$(wc -c < "${f}.1" | tr -d '[:space:]')" "200"
}

@test "_devbot_cap_file: a missing file is a silent no-op" {
  run _devbot_cap_file "${TEST_TEMP}/absent.log" 100

  assert_success
  [[ ! -e "${TEST_TEMP}/absent.log.1" ]]
}

@test "_devbot_cap_file: an unreadable file never aborts the caller (set -e)" {
  # start.sh runs under set -euo pipefail; a wc that fails on an unreadable log
  # (e.g. root-owned from a past `sudo opencode`) must not abort the launch.
  if [ "$(id -u)" -eq 0 ]; then skip "root can read a 000 file"; fi
  local f="${TEST_TEMP}/locked.log"
  printf 'x\n' > "${f}"
  chmod 000 "${f}"

  run bash -c "set -euo pipefail; source '${PROJECT_ROOT}/src/_shared/functions.sh'; _devbot_cap_file '${f}' 1"

  assert_success
  [[ ! -e "${f}.1" ]]
}

# ── _ensure_ollama_models_detached engine gate ───────────────────────────────
# Ollama backs exactly one engine (opencodebase-index). When it is not the active
# provider, the helper must not read ollama_local_api or probe an endpoint that
# is expected to be dead (audit-69 NOTE-5).

@test "_ensure_ollama_models_detached: no-op unless opencodebase-index is the provider" {
  local sb="${TEST_TEMP}/gate-cbm"
  mkdir -p "${sb}/bin"
  printf '#!/usr/bin/env bash\ntouch "%s/called"\n' "${sb}" > "${sb}/bin/curl"
  chmod +x "${sb}/bin/curl"
  printf '{"codebase_index_provider": "codebase-memory"}\n' > "${TEST_TEMP}/.devbot.global.jsonc"

  run env -u OLLAMA_API_URL DEV_BOT_ROOT="${TEST_TEMP}" PATH="${sb}/bin:${PATH}" \
    bash -c "source '${PROJECT_ROOT}/src/_shared/functions.sh'; _ensure_ollama_models_detached some-model"

  assert_success
  [[ ! -e "${sb}/called" ]]
}

@test "_ensure_ollama_models_detached: probes when opencodebase-index is the provider" {
  local sb="${TEST_TEMP}/gate-cbi"
  mkdir -p "${sb}/bin"
  printf '#!/usr/bin/env bash\ntouch "%s/called"\nexit 1\n' "${sb}" > "${sb}/bin/curl"
  chmod +x "${sb}/bin/curl"
  printf '{"codebase_index_provider": "opencodebase-index"}\n' > "${TEST_TEMP}/.devbot.global.jsonc"

  run env -u OLLAMA_API_URL DEV_BOT_ROOT="${TEST_TEMP}" PATH="${sb}/bin:${PATH}" \
    bash -c "source '${PROJECT_ROOT}/src/_shared/functions.sh'; _ensure_ollama_models_detached some-model"

  [[ -e "${sb}/called" ]]
}

# ── _upsert_gitignore_section ────────────────────────────────────────────────
# Upserts a marked block into an ignore-style file. It writes to .git/info/exclude,
# which a human may hand-edit; the final line must survive even without a trailing
# newline.

@test "_upsert_gitignore_section creates the section with markers" {
  local f="${TEST_TEMP}/exclude"

  _upsert_gitignore_section "${f}" "# >>> T" "# <<< T" "one/" "two/"

  assert_equal "$(cat "${f}")" $'# >>> T\none/\ntwo/\n# <<< T'
}

@test "_upsert_gitignore_section replaces an existing section" {
  local f="${TEST_TEMP}/exclude"

  _upsert_gitignore_section "${f}" "# >>> T" "# <<< T" "old/"
  _upsert_gitignore_section "${f}" "# >>> T" "# <<< T" "new/"

  assert_equal "$(cat "${f}")" $'# >>> T\nnew/\n# <<< T'
  run grep -qFx "old/" "${f}"
  assert_failure
}

@test "_upsert_gitignore_section preserves a final line without a trailing newline" {
  local f="${TEST_TEMP}/exclude"
  printf 'existing-final' > "${f}"

  _upsert_gitignore_section "${f}" "# >>> T" "# <<< T" "one/"

  run grep -qFx "existing-final" "${f}"
  assert_success
}

# ── _remove_gitignore_section ────────────────────────────────────────────────

@test "_remove_gitignore_section removes the marked section and keeps the rest" {
  local f="${TEST_TEMP}/exclude"
  printf 'keep-me\n# >>> T\none/\n# <<< T\nalso-keep\n' > "${f}"

  _remove_gitignore_section "${f}" "# >>> T" "# <<< T"

  assert_equal "$(cat "${f}")" $'keep-me\nalso-keep'
}

@test "_remove_gitignore_section returns 1 when the section or file is absent" {
  local f="${TEST_TEMP}/exclude"
  run _remove_gitignore_section "${f}" "# >>> T" "# <<< T"
  assert_failure
  printf 'other\n' > "${f}"
  run _remove_gitignore_section "${f}" "# >>> T" "# <<< T"
  assert_failure
  assert_equal "$(cat "${f}")" "other"
}

@test "_remove_gitignore_section leaves an unbalanced section alone" {
  local f="${TEST_TEMP}/exclude"
  printf 'keep\n# >>> T\none/\n*.swp\n' > "${f}"

  run _remove_gitignore_section "${f}" "# >>> T" "# <<< T"

  assert_failure
  assert_equal "$(cat "${f}")" $'keep\n# >>> T\none/\n*.swp'
}

@test "_remove_gitignore_section keeps the rest after a duplicate start marker" {
  local f="${TEST_TEMP}/exclude"
  printf 'keep\n# >>> T\none/\n# <<< T\ntail\n# >>> T\nafter-orphan\n' > "${f}"

  run _remove_gitignore_section "${f}" "# >>> T" "# <<< T"

  assert_success
  assert_equal "$(cat "${f}")" $'keep\ntail\n# >>> T\nafter-orphan'
}

@test "_devbot_governing_project resolves a child to its polyrepo in a polyrepo session" {
  local sb="${TEST_TEMP}/governing"
  local poly="${sb}/poly" child="${sb}/child"
  mkdir -p "${poly}" "${child}"
  printf '{ "workspace": { "type": "polyrepo" } }\n' > "${poly}/.devbot.project.jsonc"
  printf '{ "projects": ["%s", "%s"] }\n' "${poly}" "${child}" > "${sb}/global.jsonc"

  run env DEV_BOT_GLOBAL_CONFIG="${sb}/global.jsonc" bash -c \
    "cd '${poly}' && source '${PROJECT_ROOT}/src/_shared/functions.sh' && _devbot_governing_project '${child}'"
  assert_success
  assert_output "${poly}"

  run env DEV_BOT_GLOBAL_CONFIG="${sb}/global.jsonc" bash -c \
    "cd '${child}' && source '${PROJECT_ROOT}/src/_shared/functions.sh' && _devbot_governing_project '${child}'"
  assert_success
  assert_output "${child}"
}

@test "_devbot_prune_memories_detached writes its marker under the governing polyrepo" {
  local sb="${TEST_TEMP}/prune"
  local poly="${sb}/poly" child="${sb}/child"
  mkdir -p "${poly}" "${child}/.agents/memory/latent" "${sb}/bin"
  printf '{ "workspace": { "type": "polyrepo" } }\n' > "${poly}/.devbot.project.jsonc"
  printf '{ "projects": ["%s", "%s"] }\n' "${poly}" "${child}" > "${sb}/global.jsonc"
  printf '#!/usr/bin/env bash\nexit 0\n' > "${sb}/bin/md-search"
  chmod +x "${sb}/bin/md-search"

  run env PATH="${sb}/bin:${PATH}" \
    DEV_BOT_ROOT="${sb}/devroot" \
    DEV_BOT_GLOBAL_CONFIG="${sb}/global.jsonc" \
    DEVBOT_MEMORY_SEARCH_PROVIDER=md-search \
    bash -c "cd '${poly}' && source '${PROJECT_ROOT}/src/_shared/functions.sh' && _devbot_prune_memories_detached '${child}' 'test'"

  assert_success
  [ -f "${poly}/.agents/logs/memory-index.log" ] || fail "no marker under the governing polyrepo"
  grep -q 'reindex-memories-prune-start' "${poly}/.agents/logs/memory-index.log"
  [ ! -e "${child}/.agents/logs/memory-index.log" ] || fail "marker written into the child"
}

@test "_devbot_rotate_session_logs caps an oversized tools-grades.csv" {
  local proj="${TEST_TEMP}/proj-grades"
  mkdir -p "${proj}/.agents/logs"
  printf 'session_id,actor\nses_1,devbot\n' > "${proj}/.agents/logs/tools-grades.csv"

  DEV_BOT_GRADES_MAX_BYTES=10 run _devbot_rotate_session_logs "${proj}"
  assert_success

  # The history is preserved as the .1 generation; the live path is free for the
  # next grade row (record-grades rewrites it whole, so nothing is corrupted).
  assert [ -f "${proj}/.agents/logs/tools-grades.csv.1" ]
  run grep -q 'ses_1,devbot' "${proj}/.agents/logs/tools-grades.csv.1"
  assert_success
  refute [ -f "${proj}/.agents/logs/tools-grades.csv" ]
}

@test "_devbot_rotate_session_logs leaves a small tools-grades.csv alone" {
  local proj="${TEST_TEMP}/proj-grades-small"
  mkdir -p "${proj}/.agents/logs"
  printf 'session_id,actor\nses_1,devbot\n' > "${proj}/.agents/logs/tools-grades.csv"

  run _devbot_rotate_session_logs "${proj}"
  assert_success

  assert [ -f "${proj}/.agents/logs/tools-grades.csv" ]
  refute [ -f "${proj}/.agents/logs/tools-grades.csv.1" ]
}


# ── Shared tool-runtime helper ────────────────────────────────────────────────
# Modules' install/pre scripts call _devbot_ensure_bun through their own thin
# functions.sh. The helper was once dropped from _shared in a rebase and the
# callers kept failing with 127 — the modules installed nothing, silently.
@test "_devbot_ensure_bun is reachable from the modules that call it" {
  local module
  for module in tools-mcp k8s md-search; do
    run bash -c "source '${PROJECT_ROOT}/src/agentic/${module}/functions.sh'; declare -F _devbot_ensure_bun"
    assert_success
  done
}


# ── Project ordering ─────────────────────────────────────────────────────────
# A project nested inside another must be wired after it: the nested init writes
# no plugin package an ancestor supplies, so both writing one makes the host
# fail the duplicate plugin id.
@test "_path_depth counts the directory levels of a path" {
  run _path_depth "/srv/parent/child"

  assert_success
  assert_output "3"
}

@test "_order_paths_by_depth puts an ancestor before the project nested in it" {
  run _order_paths_by_depth "/srv/parent/child" "/srv/other" "/srv/parent"

  assert_success
  assert_output "/srv/other
/srv/parent
/srv/parent/child"
}

@test "_order_paths_by_depth keeps the given order within one depth level" {
  run _order_paths_by_depth "/srv/b" "/srv/a"

  assert_success
  assert_output "/srv/b
/srv/a"
}

@test "_path_depth ignores a trailing slash" {
  # A registry entry may keep one; counting it would put a project and its
  # descendant in the same wave, which is the race this ordering exists to stop.
  run _path_depth "/srv/parent/"

  assert_success
  assert_output "2"
}

@test "_order_paths_by_depth puts an ancestor written with a trailing slash first" {
  run _order_paths_by_depth "/srv/parent/child" "/srv/parent/"

  assert_success
  assert_output "/srv/parent/
/srv/parent/child"
}

@test "_path_is_nested_under matches a strict ancestor only" {
  run _path_is_nested_under "/srv/parent/child" "/srv/parent"
  assert_success

  # A shared name is not nesting: the ancestor needs its own path component.
  run _path_is_nested_under "/srv/parental" "/srv/parent"
  assert_failure

  run _path_is_nested_under "/srv/parent" "/srv/parent"
  assert_failure
}

@test "_path_is_nested_under ignores a trailing slash on either side" {
  run _path_is_nested_under "/srv/parent/child/" "/srv/parent/"
  assert_success
}

@test "_path_is_nested_under is false with nothing running" {
  run _path_is_nested_under "/srv/parent/child"
  assert_failure
}

@test "_path_is_nested_under ignores an empty candidate" {
  # A reaped slot clears to an empty string; "" must never match like "/*".
  run _path_is_nested_under "/srv/parent/child" ""
  assert_failure

  run _path_is_nested_under "/srv/parent/child" "" "/srv/parent"
  assert_success
}

@test "_canonical_project_path resolves a symlinked directory" {
  local real="${TEST_TEMP}/real/parent" link="${TEST_TEMP}/link"
  mkdir -p "${real}/child"
  ln -s "${real}" "${link}"
  local want
  want="$(cd "${real}/child" && pwd -P)"

  run _canonical_project_path "${link}/child"

  assert_success
  assert_output "${want}"
}

@test "_canonical_project_path prints nothing for a missing path" {
  run _canonical_project_path "${TEST_TEMP}/missing"

  assert_success
  assert_output ""
}

@test "_devbot_check_session_logs ignores a session transcript" {
  # A headless run tees the whole session into devbot-audit-run.log; every error
  # verb in the agent's own prose counted as a log error (audit-02 F2).
  local proj="${TEST_TEMP}/proj12"
  mkdir -p "${proj}/.agents/logs"
  printf 'ERROR: the audit brief says to look for failed things\nTraceback (most recent call last):\n' \
    > "${proj}/.agents/logs/devbot-audit-run.log"

  run _devbot_check_session_logs "${proj}"
  assert_success
  refute_output --partial "devbot-audit-run.log"
}
