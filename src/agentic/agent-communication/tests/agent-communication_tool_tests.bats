#!/usr/bin/env bats
# Tests for the agent-communication tool (tools/agent-communication.mcp.sh).
# Exercises the validator via its CLI wrapper.

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  TOOL_DIR="$MODULE_DIR/tools"
  FIXTURES="$TEST_DIR/fixtures"
  mkdir -p "$FIXTURES"
}

teardown() {
  find "$FIXTURES" -maxdepth 1 -name 'tmp.*' -exec rm -f {} + 2>/dev/null || true
}

# ── Helpers ──────────────────────────────────────────────────────────────────

write_fixture() {
  local name="$1"
  local content="$2"
  local path="$FIXTURES/$name"
  printf '%s' "$content" > "$path"
  printf '%s' "$path"
}

# ── Tool file exists ─────────────────────────────────────────────────────────

@test "tool agent-communication: shell wrapper exists and is executable" {
  [ -f "$TOOL_DIR/agent-communication.mcp.sh" ]
  [ -x "$TOOL_DIR/agent-communication.mcp.sh" ]
}

@test "tool agent-communication: mcp-meta reports valid metadata" {
  run bash "$TOOL_DIR/agent-communication.mcp.sh" mcp-meta
  assert_success
  run python3 -c "import json,sys; json.loads(sys.stdin.read()); print('VALID')" <<< "$output"
  assert_output "VALID"
}

# ── validateMessage: [FINISHED] marker ──────────────────────────────────────────

@test "tool agent-communication: detects [FINISHED] marker" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'All work is complete.\n\n[FINISHED]'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success
  [[ "$output" == *"OK — terminal marker found"* ]] || fail "expected OK (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "tool agent-communication: detects [BLOCKED] marker" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Cannot proceed.\n\n[BLOCKED] CI pipeline is failing'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success
  [[ "$output" == *"OK — terminal marker found"* ]] || fail "expected OK (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "tool agent-communication: detects [NEEDS_INPUT] marker" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Two approaches.\n\n[NEEDS_INPUT] Should we use Redis?'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success
  [[ "$output" == *"OK — terminal marker found"* ]] || fail "expected OK (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "tool agent-communication: rejects [PARTIAL], retired from the marker set" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Domain model done.\n\n[PARTIAL] Controller still needed'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_failure
  [[ "$output" == *"Missing terminal marker"* ]] || fail "expected 'Missing terminal marker' (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "tool agent-communication: detects [WAITING_FOR_PTY] marker" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Spawned the build; waiting for it to finish.\n\n[WAITING_FOR_PTY]'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success
  [[ "$output" == *"OK — terminal marker found"* ]] || fail "expected OK (got: ${output:0:300})"

  rm -f "$tmpfile"
}

# ── Terminal marker: which marker the message actually ends on ───────────────

@test "tool agent-communication: names the terminal marker on the pass line" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'All work is complete.\n\n[FINISHED]'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success
  [[ "$output" == *"terminal marker found: FINISHED"* ]] || fail "expected FINISHED (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "tool agent-communication: names the marker leading the last line" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Cannot proceed.\n\n[BLOCKED] CI pipeline is failing'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success
  [[ "$output" == *"terminal marker found: BLOCKED"* ]] || fail "expected BLOCKED (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "tool agent-communication: names no terminal marker when it only appears in the body" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'The markers are [NEEDS_INPUT], [BLOCKED] and [FINISHED].\n\nWhich one applies here?'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success
  [[ "$output" == *"OK — terminal marker found"* ]] || fail "expected OK (got: ${output:0:300})"
  [[ "$output" != *"terminal marker found:"* ]] || fail "a body marker is not terminal (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "tool agent-communication: names no terminal marker when it trails prose on the last line" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Here is why [BLOCKED] applies better than the rest.'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success
  [[ "$output" == *"OK — terminal marker found"* ]] || fail "expected OK (got: ${output:0:300})"
  [[ "$output" != *"terminal marker found:"* ]] || fail "a mid-line marker is not terminal (got: ${output:0:300})"

  rm -f "$tmpfile"
}

# ── Drift guard: the skill is the single source of truth for the marker set ──

@test "tool agent-communication: accepts every marker defined in the skill table" {
  local skill="$MODULE_DIR/skills/SKILL.md"
  local markers marker tmpfile
  markers="$(grep -oE '^\| *`\[[A-Z_]+\]`' "$skill" | grep -oE '\[[A-Z_]+\]' | sort -u)"
  [ -n "$markers" ] || fail "no markers parsed from $skill"

  while IFS= read -r marker; do
    tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"
    python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Paused.\n\n$marker'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"
    run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
    assert_success
    rm -f "$tmpfile"
  done <<< "$markers"
}

# ── validateMessage: missing marker ───────────────────────────────────────────

@test "tool agent-communication: flags missing terminal marker" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Just some work in progress'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_failure
  [[ "$output" == *"Missing terminal marker"* ]] || fail "expected 'Missing terminal marker' (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "tool agent-communication: empty message passes (no content to check)" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': ''}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success
  [[ "$output" == *"empty message, nothing to validate"* ]] || fail "expected an explicit empty-message result (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "tool agent-communication: empty stdin is an explicit empty-message result" {
  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file - < /dev/null

  assert_success
  [[ "$output" == *"empty message, nothing to validate"* ]] || fail "expected an explicit empty-message result (got: ${output:0:300})"
}

# ── validateMessage: fenced code block ───────────────────────────────────────

@test "tool agent-communication: detects marker after fenced code block" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Here is the implementation:\n\n\`\`\`typescript\nfunction add(a: number, b: number): number {\n  return a + b;\n}\n\`\`\`\n\n[FINISHED]'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success
  [[ "$output" == *"OK — terminal marker found"* ]] || fail "expected OK after fenced block (got: ${output:0:300})"

  rm -f "$tmpfile"
}

# ── validateMessage: error cases ──────────────────────────────────────────────

@test "tool agent-communication: fails on non-existent file" {
  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "/nonexistent/path.json"
  assert_failure
  [[ "$output" == *"Message file not found"* ]] || fail "expected 'not found' (got: ${output:0:300})"
}

@test "tool agent-communication: fails when --msg-file missing" {
  run bash "$TOOL_DIR/agent-communication.mcp.sh"
  assert_failure
  [[ "$output" == *"msg-file"* ]] || fail "expected msg-file error (got: ${output:0:300})"
}

@test "tool agent-communication: fails on invalid JSON" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"
  echo "not valid json" > "$tmpfile"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_failure
  [[ "$output" == *"Invalid JSON"* ]] || fail "expected 'Invalid JSON' (got: ${output:0:300})"

  rm -f "$tmpfile"
}

# ── Pull requests must be referenced by URL ──────────────────────────────────

@test "tool agent-communication: rejects a PR table referenced by number" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': '| Repo | PR |\n| --- | --- |\n| core | #4988 |\n| audit-log | #177 |\n\n[FINISHED]'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_failure
  [[ "$output" == *"referenced by URL"* ]] || fail "expected a URL requirement (got: ${output:0:300})"
  [[ "$output" == *"#4988"* ]] || fail "expected the offending number (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "tool agent-communication: accepts PRs referenced by URL" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': '| Repo | PR |\n| --- | --- |\n| core | [GET-E/core#4988](https://github.com/GET-E/core/pull/4988) |\n\n[FINISHED]'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success

  rm -f "$tmpfile"
}

@test "tool agent-communication: ignores bare numbers when no PR is mentioned" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Split into 3 of the #12 series.\n\n[FINISHED]'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success

  rm -f "$tmpfile"
}

@test "tool agent-communication: rejects plural PR references by number" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Opened these PRs: #4988 and #177.\n\n[FINISHED]'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_failure
  [[ "$output" == *"referenced by URL"* ]] || fail "expected a URL requirement (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "tool agent-communication: fails when the PR-reference checker cannot run" {
  local tmpfile fakebin
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"
  fakebin="$(mktemp -d)"

  printf '#!/usr/bin/env bash\nexit 1\n' > "$fakebin/python3"
  chmod +x "$fakebin/python3"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'All done.\n\n[FINISHED]'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run env PATH="$fakebin:$PATH" bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_failure
  [[ "$output" == *"could not run"* ]] || fail "expected the checker failure to surface (got: ${output:0:300})"

  rm -f "$tmpfile"
  rm -rf "$fakebin"
}

@test "tool agent-communication: a malformed pull URL does not satisfy a reference" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'PR #4988 — https://github.com/GET-E/core/pull/4988abc\n\n[FINISHED]'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_failure
  [[ "$output" == *"#4988"* ]] || fail "expected the unlinked reference (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "tool agent-communication: rejects a repository-qualified reference without a URL" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Opened PR GET-E/core#4988 for review.\n\n[FINISHED]'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_failure
  [[ "$output" == *"GET-E/core#4988"* ]] || fail "expected the qualified reference (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "tool agent-communication: a URL for another repo does not satisfy a reference" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'PR GET-E/core#4988 is unrelated to https://github.com/GET-E/other/pull/4988\n\n[FINISHED]'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_failure
  [[ "$output" == *"GET-E/core#4988"* ]] || fail "expected the cross-repo reference (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "tool agent-communication: accepts a pull URL followed by sentence punctuation" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'PR #4988 — https://github.com/GET-E/core/pull/4988.\n\n[FINISHED]'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success

  rm -f "$tmpfile"
}

@test "tool agent-communication: does not demand a URL for an issue reference" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Merged the PR; tracked in issue #42.\n\n[FINISHED]'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success

  rm -f "$tmpfile"
}

# ── validateMessage: user messages are always valid ───────────────────────────

@test "tool agent-communication: user messages always pass (no marker check)" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'user'}, 'parts': [{'type': 'text', 'text': 'Can you help me with the login?'}]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success
  [[ "$output" == *"OK — terminal marker found"* ]] || fail "expected OK for user message (got: ${output:0:300})"

  rm -f "$tmpfile"
}

# ── validateMessage: multi-part messages ──────────────────────────────────────

@test "tool agent-communication: handles multi-part messages" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [
    {'type': 'text', 'text': 'First part of the response.'},
    {'type': 'text', 'text': 'Second part.\n\n[FINISHED]'}
]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_success
  [[ "$output" == *"OK — terminal marker found"* ]] || fail "expected OK for multi-part (got: ${output:0:300})"

  rm -f "$tmpfile"
}

@test "multi-part: a marker in its own part still leads the last line" {
  # The v2 nudge and the Claude Code builder both flatten parts with a
  # newline; gluing them here would make one message a claim on one path and
  # not a claim on the other.
  local f; f="$(wait_fixture "[{'type':'text','text':'Waiting on the build.'},{'type':'text','text':'[WAITING_FOR_PTY]'}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 3
  rm -f "$f"
}

@test "tool agent-communication: handles multi-part missing marker" {
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"

  python3 -c "
import json
msg = {'info': {'role': 'assistant'}, 'parts': [
    {'type': 'text', 'text': 'First part.'},
    {'type': 'text', 'text': 'Second part without marker'}
]}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$tmpfile"
  assert_failure
  [[ "$output" == *"Missing terminal marker"* ]] || fail "expected 'Missing terminal marker' (got: ${output:0:300})"

  rm -f "$tmpfile"
}

# ── [WAITING_FOR_PTY] evidence (--require-wait) ──────────────────────────────
# The marker asserts a wait the agent started. Only the caller that holds the
# message's tool parts can check that, so the hook passes --require-wait; a
# text-only caller keeps the old behaviour.

wait_fixture() {
  local parts="$1"
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"
  python3 -c "
import json, sys
msg = {'info': {'role': 'assistant'}, 'parts': $parts}
with open('$tmpfile', 'w') as f:
    json.dump(msg, f)
"
  printf '%s' "$tmpfile"
}

# A whole turn: one entry per message, the shape the hook writes when a host
# splits a turn across steps.
turn_fixture() {
  local messages="$1"
  local tmpfile
  tmpfile="$(mktemp "$FIXTURES/tmp.XXXXXX.json")"
  python3 -c "
import json, sys
msgs = $messages
with open('$tmpfile', 'w') as f:
    json.dump(msgs, f)
"
  printf '%s' "$tmpfile"
}

@test "wait evidence: a completed pty_spawn backs the marker" {
  local f; f="$(wait_fixture "[{'type':'text','text':'Spawned it.\n\n[WAITING_FOR_PTY]'},{'type':'tool','tool':'pty_spawn','status':'completed'}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_success
  [[ "$output" == *"OK — terminal marker found"* ]] || fail "expected OK (got: ${output:0:300})"
  rm -f "$f"
}

@test "wait evidence: a backgrounded bash backs the marker" {
  local f; f="$(wait_fixture "[{'type':'text','text':'Running the suite.\n\n[WAITING_FOR_PTY]'},{'type':'tool','tool':'bash','status':'completed','background':True}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_success
  rm -f "$f"
}

@test "wait evidence: a marker with no tool part is a finding" {
  local f; f="$(wait_fixture "[{'type':'text','text':'Waiting on the build.\n\n[WAITING_FOR_PTY]'}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 3
  [[ "$output" == *"started no wait"* ]] || fail "expected 'started no wait' (got: ${output:0:300})"
  rm -f "$f"
}

@test "wait evidence: a foreground bash is not a wait" {
  local f; f="$(wait_fixture "[{'type':'text','text':'Waiting.\n\n[WAITING_FOR_PTY]'},{'type':'tool','tool':'bash','status':'completed','background':False}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 3
  rm -f "$f"
}

@test "wait evidence: a failed spawn is not a wait" {
  local f; f="$(wait_fixture "[{'type':'text','text':'Waiting.\n\n[WAITING_FOR_PTY]'},{'type':'tool','tool':'pty_spawn','status':'error'}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 3
  rm -f "$f"
}

@test "wait evidence: a missing marker stays exit 1, not 3" {
  local f; f="$(wait_fixture "[{'type':'text','text':'No marker here.'}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 1
  rm -f "$f"
}

@test "wait evidence: a quoted marker that ends on [FINISHED] is no claim" {
  # The module's own prose mentions the marker; only a marker leading the last
  # line is a claim, or every doc turn would be judged an unbacked wait.
  local f; f="$(wait_fixture "[{'type':'text','text':'The [WAITING_FOR_PTY] marker asserts a wait.\n\n[FINISHED]'}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_success
  rm -f "$f"
}

@test "wait evidence: without --require-wait the old behaviour stands" {
  local f; f="$(wait_fixture "[{'type':'text','text':'Waiting.\n\n[WAITING_FOR_PTY]'}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f"

  assert_success
  rm -f "$f"
}

@test "wait evidence: other markers are unaffected by --require-wait" {
  local f; f="$(wait_fixture "[{'type':'text','text':'Done.\n\n[FINISHED]'}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_success
  rm -f "$f"
}

# ── [WAITING_FOR_SUBAGENT] evidence (--require-wait) ─────────────────────────
# The second turn-ender: a delegation the agent started and is still waiting on.
# A harness whose delegation returns immediately ends its turn while the child
# runs; that is a pause, not a stall, and a work-terminal marker would misreport it.

@test "subagent evidence: the marker is terminal without the flag" {
  local f; f="$(wait_fixture "[{'type':'text','text':'Delegated.\n\n[WAITING_FOR_SUBAGENT]'}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f"

  assert_success
  [[ "$output" == *"terminal marker found: WAITING_FOR_SUBAGENT"* ]] || fail "expected the marker named (got: ${output:0:300})"
  rm -f "$f"
}

@test "subagent evidence: a completed delegation backs the marker" {
  # The shape the v2 host writes: the call returns at once, the child runs on.
  local f; f="$(wait_fixture "[{'type':'text','text':'Scout is gathering.\n\n[WAITING_FOR_SUBAGENT]'},{'type':'tool','tool':'subagent','status':'completed'}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_success
  rm -f "$f"
}

@test "subagent evidence: a marker with no delegation is a finding" {
  local f; f="$(wait_fixture "[{'type':'text','text':'Waiting on the scout.\n\n[WAITING_FOR_SUBAGENT]'}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 3
  [[ "$output" == *"delegated nothing"* ]] || fail "expected 'delegated nothing' (got: ${output:0:300})"
  rm -f "$f"
}

@test "subagent evidence: a failed delegation is not a delegation" {
  local f; f="$(wait_fixture "[{'type':'text','text':'Waiting.\n\n[WAITING_FOR_SUBAGENT]'},{'type':'tool','tool':'subagent','status':'error'}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 3
  rm -f "$f"
}

@test "subagent evidence: a blocking task is not a delegation still running" {
  # A v1 host blocks on `task`: when the turn ends, the child has returned.
  local f; f="$(wait_fixture "[{'type':'text','text':'Waiting.\n\n[WAITING_FOR_SUBAGENT]'},{'type':'tool','tool':'task','status':'completed'}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 3
  rm -f "$f"
}

# ── Turn-wide evidence ───────────────────────────────────────────────────────
# A host writes one message per step, so the call and the closing text are never
# in the same message. Judging the last message alone calls a real delegation
# unbacked and reports a legitimate pause as a stall.

@test "turn evidence: a delegation in an earlier message backs the marker" {
  local f; f="$(turn_fixture "[
    {'info': {'role': 'user'}, 'parts': [{'type': 'text', 'text': 'gather context'}]},
    {'info': {'role': 'assistant'}, 'parts': [{'type': 'tool', 'tool': 'subagent', 'status': 'completed'}]},
    {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Scout is gathering.\n\n[WAITING_FOR_SUBAGENT]'}]}
  ]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_success
  [[ "$output" == *"terminal marker found: WAITING_FOR_SUBAGENT"* ]] || fail "expected the marker named (got: ${output:0:300})"
  rm -f "$f"
}

@test "turn evidence: a delegation from an earlier turn backs nothing" {
  local f; f="$(turn_fixture "[
    {'info': {'role': 'user'}, 'parts': []},
    {'info': {'role': 'assistant'}, 'parts': [{'type': 'tool', 'tool': 'subagent', 'status': 'completed'}]},
    {'info': {'role': 'user'}, 'parts': []},
    {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Waiting.\n\n[WAITING_FOR_SUBAGENT]'}]}
  ]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 3
  [[ "$output" == *"delegated nothing"* ]] || fail "expected 'delegated nothing' (got: ${output:0:300})"
  rm -f "$f"
}

@test "turn evidence: a backgrounded shell in an earlier message backs a pty claim" {
  local f; f="$(turn_fixture "[
    {'info': {'role': 'user'}, 'parts': []},
    {'info': {'role': 'assistant'}, 'parts': [{'type': 'tool', 'tool': 'bash', 'status': 'completed', 'background': True}]},
    {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Running the suite.\n\n[WAITING_FOR_PTY]'}]}
  ]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_success
  rm -f "$f"
}

@test "turn evidence: the marker is read from the message that ends the turn" {
  local f; f="$(turn_fixture "[
    {'info': {'role': 'user'}, 'parts': []},
    {'info': {'role': 'assistant'}, 'parts': [{'type': 'tool', 'tool': 'subagent', 'status': 'completed'}]},
    {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Done.\n\n[FINISHED]'}]}
  ]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_success
  [[ "$output" == *"terminal marker found: FINISHED"* ]] || fail "expected FINISHED (got: ${output:0:300})"
  rm -f "$f"
}

@test "turn evidence: a final entry with no text is a missing marker" {
  # The marker must lead the last line of the turn. A turn that ends on a tool
  # call has not ended on a marker, however loud an earlier message was.
  local f; f="$(turn_fixture "[
    {'info': {'role': 'user'}, 'parts': []},
    {'info': {'role': 'assistant'}, 'parts': [{'type': 'text', 'text': 'Done.\n\n[FINISHED]'}]},
    {'info': {'role': 'assistant'}, 'parts': [{'type': 'tool', 'tool': 'subagent', 'status': 'completed'}]}
  ]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 1
  [[ "$output" == *"last message carries no text"* ]] || fail "expected the missing-marker message (got: ${output:0:200})"
  rm -f "$f"
}

@test "payload shape: a bare array of numbers is a parse error, never a finding" {
  local f; f="$(write_fixture 'shape-numbers.json' '[1,2]')"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 2
  [[ "$output" == *"array of them for one turn"* ]] || fail "expected the shape message (got: ${output:0:200})"
  rm -f "$f"
}

@test "payload shape: an array element that is not an object is a parse error" {
  local f; f="$(write_fixture 'shape-mixed.json' '[{"info":{"role":"assistant"},"parts":[]},5]')"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 2
  rm -f "$f"
}

@test "payload shape: a message whose info is not an object is a parse error" {
  # jq fails its own read on this shape; under `set -e` that status would escape
  # the documented contract, and the hook's status-2 handling would miss it.
  local f; f="$(write_fixture 'shape-badinfo.json' '{"info":"not-an-object","parts":[]}')"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 2
  rm -f "$f"
}

@test "payload shape: a message whose parts are not an array is a parse error" {
  local f; f="$(write_fixture 'shape-badparts.json' '{"info":{"role":"assistant"},"parts":"nope"}')"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 2
  rm -f "$f"
}

@test "payload shape: an empty array is quiet, not an error" {
  local f; f="$(write_fixture 'shape-empty.json' '[]')"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_success
  rm -f "$f"
}

@test "subagent evidence: a background task call backs the marker" {
  # Claude Code's async delegation: the adapter lowercases Task and lifts
  # run_in_background into background.
  local f; f="$(wait_fixture "[{'type':'text','text':'Waiting.\n\n[WAITING_FOR_SUBAGENT]'},{'type':'tool','tool':'task','status':'completed','background':True}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_success
  rm -f "$f"
}

@test "subagent evidence: a background agent call backs the marker" {
  local f; f="$(wait_fixture "[{'type':'text','text':'Waiting.\n\n[WAITING_FOR_SUBAGENT]'},{'type':'tool','tool':'agent','status':'completed','background':True}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_success
  rm -f "$f"
}

@test "subagent evidence: a background delegation does not back the pty marker" {
  local f; f="$(wait_fixture "[{'type':'text','text':'Waiting.\n\n[WAITING_FOR_PTY]'},{'type':'tool','tool':'task','status':'completed','background':True}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 3
  rm -f "$f"
}

@test "subagent evidence: a backgrounded shell does not back the subagent marker" {
  local f; f="$(wait_fixture "[{'type':'text','text':'Waiting.\n\n[WAITING_FOR_SUBAGENT]'},{'type':'tool','tool':'bash','status':'completed','background':True}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 3
  rm -f "$f"
}

@test "subagent evidence: a delegation does not back the pty marker" {
  local f; f="$(wait_fixture "[{'type':'text','text':'Waiting.\n\n[WAITING_FOR_PTY]'},{'type':'tool','tool':'subagent','status':'completed'}]")"

  run bash "$TOOL_DIR/agent-communication.mcp.sh" --msg-file "$f" --require-wait

  assert_equal "$status" 3
  rm -f "$f"
}
