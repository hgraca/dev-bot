#!/usr/bin/env bats
# src/agentic/agent-communication/tests/claudecode_idle_tests.bats
# The Claude Code Stop hook path: the transcript's last assistant turn is
# validated and its marker is published to herdr as a display-only token.

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "${TEST_DIR}/.." && pwd)"
  SCRIPT="${MODULE_DIR}/tools/claudecode-idle.sh"

  SANDBOX="$(mktemp -d)"
  HERDR_CALLS="${SANDBOX}/herdr.calls"
  : >"${HERDR_CALLS}"

  cat >"${SANDBOX}/herdr" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"${HERDR_CALLS}"
exit 0
EOF
  chmod +x "${SANDBOX}/herdr"

  export HERDR_ENV=1
  export HERDR_PANE_ID=w1:p1
  export HERDR_BIN_PATH="${SANDBOX}/herdr"
}

teardown() {
  rm -rf "${SANDBOX}" 2>/dev/null || true
}

# _transcript <name> <assistant-text>: one user turn, then an assistant turn
# carrying that text, as Claude Code writes its JSONL.
_transcript() {
  local path="${SANDBOX}/$1.jsonl"
  python3 - "$path" "$2" <<'PY'
import json, sys
path, text = sys.argv[1], sys.argv[2]
with open(path, "w") as f:
    f.write(json.dumps({"type": "user", "message": {"role": "user", "content": [{"type": "text", "text": "go"}]}}) + "\n")
    f.write(json.dumps({"type": "assistant", "message": {"role": "assistant", "content": [
        {"type": "text", "text": "done"},
        {"type": "tool_use", "name": "Bash", "input": {"command": "true"}},
        {"type": "text", "text": text},
    ]}}) + "\n")
print(path)
PY
}

# _guidance <output>: the Stop guidance a hook emitted, or empty.
_guidance() {
  [[ -n "$1" ]] || return 0
  python3 -c 'import json,sys
d = json.load(sys.stdin)
print((d.get("hookSpecificOutput") or {}).get("additionalContext", ""))' <<<"$1"
}

@test "publishes the marker the last assistant turn ends on" {
  t="$(_transcript marker '[BLOCKED]')"
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  run cat "${HERDR_CALLS}"
  assert_output --partial "--token devbot=BLOCKED"
  assert_output --partial "--state-label idle=unfinished"
  assert_output --partial "--state-label done=unfinished"
  assert_output --partial "pane report-metadata w1:p1"
}

@test "clears the token when the turn does not end on a marker" {
  t="$(_transcript midbody 'Here is why [BLOCKED] applies.')"
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  run cat "${HERDR_CALLS}"
  assert_output --partial "--token devbot="
  assert_output --partial "--clear-state-labels"
  refute_output --partial "devbot=BLOCKED"
}

@test "does nothing without a transcript (the opencode hosts)" {
  run bash "${SCRIPT}" --transcript ""
  assert_success
  [ ! -s "${HERDR_CALLS}" ]
}

@test "does nothing outside a herdr pane" {
  t="$(_transcript outside '[FINISHED]')"
  unset HERDR_ENV
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  [ ! -s "${HERDR_CALLS}" ]
}

@test "does nothing when the last turn is not an assistant turn" {
  t="${SANDBOX}/user-only.jsonl"
  python3 - "$t" <<'PY'
import json, sys
with open(sys.argv[1], "w") as f:
    f.write(json.dumps({"type": "user", "message": {"role": "user", "content": [{"type": "text", "text": "[FINISHED]"}]}}) + "\n")
PY
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  [ ! -s "${HERDR_CALLS}" ]
}

@test "publishes the marker from an earlier record of the last turn" {
  # Claude Code writes one record per content block, repeating the message id.
  t="${SANDBOX}/grouped.jsonl"
  python3 - "$t" <<'PY'
import json, sys
rec = lambda block: {"type": "assistant", "message": {"id": "m1", "role": "assistant", "content": [block]}}
with open(sys.argv[1], "w") as f:
    f.write(json.dumps({"type": "user", "message": {"role": "user", "content": [{"type": "text", "text": "go"}]}}) + "\n")
    f.write(json.dumps(rec({"type": "text", "text": "Done."})) + "\n")
    f.write(json.dumps(rec({"type": "tool_use", "name": "Bash", "input": {"command": "true"}})) + "\n")
    f.write(json.dumps(rec({"type": "text", "text": "[FINISHED]"})) + "\n")
PY
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  run cat "${HERDR_CALLS}"
  assert_output --partial "--token devbot=FINISHED"
  assert_output --partial "--clear-state-labels"
}

@test "a [WAITING_FOR_PTY] that started no wait guides the stop" {
  t="$(_transcript waiting '[WAITING_FOR_PTY]')"
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  [[ "$(_guidance "$output")" == *"started no wait"* ]] || fail "expected the nudge (got: $output)"
  # Guidance, not a block: a hook error would surface for a rule the agent
  # simply forgot.
  [[ "$output" != *'"decision"'* ]] || fail "unexpected decision key (got: $output)"
  [ ! -s "${HERDR_CALLS}" ]
}

# _delegation_transcript <name> <marker> <errored>: an assistant turn that
# delegates through Claude Code's `Task`, optionally with a failed result.
_delegation_transcript() {
  local path="${SANDBOX}/$1.jsonl"
  python3 - "$path" "$2" "$3" <<'PY'
import json, sys
path, marker, errored = sys.argv[1], sys.argv[2], sys.argv[3] == "error"
content = [
    {"type": "tool_use", "id": "tu_1", "name": "Task", "input": {"run_in_background": True}},
]
if errored:
    content.append(
        {"type": "tool_result", "tool_use_id": "tu_1", "is_error": True, "content": "boom"}
    )
content.append({"type": "text", "text": "Scout is gathering.\n\n" + marker})
with open(path, "w") as f:
    f.write(json.dumps({"type": "assistant", "message": {"role": "assistant", "content": content}}) + "\n")
print(path)
PY
}

@test "an errored async delegation does not back the marker" {
  # A failed Task still has a tool_use block; without the result state it would
  # read as a live delegation and silence both the finding and the nudge.
  t="$(_delegation_transcript errored '[WAITING_FOR_SUBAGENT]' error)"
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  [[ "$(_guidance "$output")" == *"delegated nothing"* ]] || fail "expected the nudge (got: $output)"
  [ ! -s "${HERDR_CALLS}" ]
}

@test "a background async delegation backs the marker" {
  t="$(_delegation_transcript completed '[WAITING_FOR_SUBAGENT]' ok)"
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  [[ -z "$(_guidance "$output")" ]] || fail "expected no nudge (got: $output)"
  run cat "${HERDR_CALLS}"
  assert_output --partial "--token devbot=WAITING_FOR_SUBAGENT"
  assert_output --partial "--state-label idle=working (subagent)"
  assert_output --partial "--state-label done=working (subagent)"
}

# Claude Code writes the tool result as a user record between the call and the
# text that ends the turn. That result is the harness answering a call, not a new
# instruction, so the delegation is still inside the turn — judging the last
# message alone reports a legitimate pause as unbacked.
_split_turn_transcript() {
  local path="${SANDBOX}/$1.jsonl"
  python3 - "$path" "$2" <<'PY'
import json, sys
path, second_prompt = sys.argv[1], sys.argv[2] == "yes"
records = [
    {"type": "user", "message": {"role": "user", "content": [{"type": "text", "text": "gather context"}]}},
    {"type": "assistant", "message": {"role": "assistant", "content": [
        {"type": "tool_use", "id": "tu_1", "name": "Task", "input": {"run_in_background": True}}]}},
    {"type": "user", "message": {"role": "user", "content": [
        {"type": "tool_result", "tool_use_id": "tu_1", "content": "task_1"}]}},
]
if second_prompt:
    records.append({"type": "user", "message": {"role": "user", "content": [
        {"type": "text", "text": "and now something else"}]}})
records.append({"type": "assistant", "message": {"role": "assistant", "content": [
    {"type": "text", "text": "Scout is gathering.\n\n[WAITING_FOR_SUBAGENT]"}]}})
with open(path, "w") as f:
    for record in records:
        f.write(json.dumps(record) + "\n")
print(path)
PY
}

@test "a delegation in an earlier message of the same turn backs the marker" {
  t="$(_split_turn_transcript split no)"
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  [[ -z "$(_guidance "$output")" ]] || fail "expected no nudge (got: $output)"
  run cat "${HERDR_CALLS}"
  assert_output --partial "--token devbot=WAITING_FOR_SUBAGENT"
}

@test "a delegation from before the last instruction backs nothing" {
  t="$(_split_turn_transcript split-old yes)"
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  [[ "$(_guidance "$output")" == *"delegated nothing"* ]] || fail "expected the nudge (got: $output)"
}

@test "an errored delegation reported in a user record backs nothing" {
  # Claude Code reports a tool's failure in a user record, not in the
  # assistant's. Missing it marks a failed delegation as live, which silences
  # the nudge for a turn that is actually stalled.
  t="${SANDBOX}/errored-split.jsonl"
  python3 - "$t" <<'PY'
import json, sys
records = [
    {"type": "user", "message": {"role": "user", "content": [
        {"type": "text", "text": "gather context"}]}},
    {"type": "assistant", "message": {"role": "assistant", "content": [
        {"type": "tool_use", "id": "tu_1", "name": "Task", "input": {"run_in_background": True}}]}},
    {"type": "user", "message": {"role": "user", "content": [
        {"type": "tool_result", "tool_use_id": "tu_1", "is_error": True, "content": "boom"}]}},
    {"type": "assistant", "message": {"role": "assistant", "content": [
        {"type": "text", "text": "Scout is gathering.\n\n[WAITING_FOR_SUBAGENT]"}]}},
]
with open(sys.argv[1], "w") as f:
    for record in records:
        f.write(json.dumps(record) + "\n")
PY
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  [[ "$(_guidance "$output")" == *"delegated nothing"* ]] || fail "expected the nudge (got: $output)"
}

@test "the guidance does not depend on a herdr pane" {  t="$(_transcript waiting-outside '[WAITING_FOR_PTY]')"
  unset HERDR_ENV
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  [[ "$(_guidance "$output")" == *"started no wait"* ]] || fail "expected the nudge (got: $output)"
}

@test "the real Stop dispatcher carries the guidance to the host" {
  # The registered Stop hook is on-hooks.py, not this script: guidance that
  # stops at the dispatcher never reaches Claude Code.
  t="$(_transcript dispatcher '[WAITING_FOR_PTY]')"
  dispatcher="${MODULE_DIR}/../../harnesses/claudecode/hooks/on-hooks.py"
  payload="{\"cwd\":\"${SANDBOX}\",\"session_id\":\"s1\",\"transcript_path\":\"${t}\"}"

  run env -u CLAUDE_PROJECT_DIR -u CLAUDE_ENV_FILE \
    bash -c 'printf "%s" "$1" | python3 "$2" stop' _ "${payload}" "${dispatcher}"

  assert_success
  [[ "$(_guidance "$output")" == *"started no wait"* ]] ||
    fail "the dispatcher did not carry the guidance (got: $output)"
}

@test "an unbacked wait in a subagent transcript does not block the parent" {
  mkdir -p "${SANDBOX}/proj/subagents"
  t="$(_transcript subagent-waiting '[WAITING_FOR_PTY]')"
  mv "${t}" "${SANDBOX}/proj/subagents/agent-1.jsonl"
  run bash "${SCRIPT}" --transcript "${SANDBOX}/proj/subagents/agent-1.jsonl"
  assert_success
  [ -z "$output" ]
}

@test "publishes [WAITING_FOR_PTY] backed by a background Bash" {
  t="${SANDBOX}/waiting-backed.jsonl"
  python3 - "$t" <<'PY'
import json, sys
with open(sys.argv[1], "w") as f:
    f.write(json.dumps({"type": "assistant", "message": {"id": "m1", "role": "assistant", "content": [
        {"type": "text", "text": "Spawned it."},
        {"type": "tool_use", "name": "Bash", "input": {"command": "make test", "run_in_background": True}},
        {"type": "text", "text": "[WAITING_FOR_PTY]"},
    ]}}) + "\n")
PY
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  [ -z "$output" ]
  run cat "${HERDR_CALLS}"
  assert_output --partial "--token devbot=WAITING_FOR_PTY"
  assert_output --partial "--state-label idle=working (pty)"
  assert_output --partial "--state-label done=working (pty)"
}

@test "finds a wait that started before a very large turn" {
  # The background tool sits outside the 256 KiB window; widening must find it
  # or the wait marker is cleared as unbacked.
  t="${SANDBOX}/large-turn.jsonl"
  python3 - "$t" <<'PY'
import json, sys
# One record per content block, as Claude Code writes them.
def rec(block):
    return {"type": "assistant", "message": {"id": "m1", "role": "assistant", "content": [block]}}
with open(sys.argv[1], "w") as f:
    for block in (
        {"type": "tool_use", "name": "Bash", "input": {"command": "make test", "run_in_background": True}},
        {"type": "text", "text": "working" * 40000},
        {"type": "text", "text": "[WAITING_FOR_PTY]"},
    ):
        f.write(json.dumps(rec(block)) + "\n")
PY
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  run cat "${HERDR_CALLS}"
  assert_output --partial "--token devbot=WAITING_FOR_PTY"
}

@test "finds the turn behind a long run of other records" {
  t="${SANDBOX}/long-prefix.jsonl"
  python3 - "$t" <<'PY'
import json, sys
with open(sys.argv[1], "w") as f:
    for i in range(4000):
        f.write(json.dumps({"type": "user", "message": {"role": "user", "content": [
            {"type": "text", "text": "x" * 200}]}}) + "\n")
    f.write(json.dumps({"type": "assistant", "message": {"id": "m1", "role": "assistant", "content": [
        {"type": "text", "text": "[FINISHED]"}]}}) + "\n")
PY
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  run cat "${HERDR_CALLS}"
  assert_output --partial "--token devbot=FINISHED"
}

@test "a subagent transcript never publishes" {
  # A delegated agent shares the pane: its Stop hook must not claim the turn.
  mkdir -p "${SANDBOX}/proj/subagents"
  t="$(_transcript subagent '[FINISHED]')"
  mv "${t}" "${SANDBOX}/proj/subagents/agent-1.jsonl"
  run bash "${SCRIPT}" --transcript "${SANDBOX}/proj/subagents/agent-1.jsonl"
  assert_success
  [ ! -s "${HERDR_CALLS}" ]
}

@test "publishes from a transcript outside a subagents directory" {
  mkdir -p "${SANDBOX}/proj"
  t="$(_transcript top '[FINISHED]')"
  mv "${t}" "${SANDBOX}/proj/session.jsonl"
  run bash "${SCRIPT}" --transcript "${SANDBOX}/proj/session.jsonl"
  assert_success
  run cat "${HERDR_CALLS}"
  assert_output --partial "--token devbot=FINISHED"
}

@test "an id-less assistant turn is read from the tail, never widened for" {
  # Nothing identifies a wider turn, so the scan must settle on what it has
  # instead of re-reading the file on every Stop.
  t="${SANDBOX}/idless.jsonl"
  python3 - "$t" <<'PY'
import json, sys
with open(sys.argv[1], "w") as f:
    for _ in range(4000):
        f.write(json.dumps({"type": "user", "message": {"role": "user", "content": [
            {"type": "text", "text": "x" * 200}]}}) + "\n")
    f.write(json.dumps({"type": "assistant", "message": {"role": "assistant", "content": [
        {"type": "text", "text": "[FINISHED]"}]}}) + "\n")
PY
  run bash "${SCRIPT}" --transcript "${t}"
  assert_success
  run cat "${HERDR_CALLS}"
  assert_output --partial "--token devbot=FINISHED"
}

@test "a turn larger than the window cap is not published, and the scan ends" {
  # Accepting a partial turn would clear a valid wait; spinning would hang the
  # Stop hook. The cap must end the scan with nothing published.
  t="${SANDBOX}/oversized.jsonl"
  python3 - "$t" <<'PY'
import json, sys
with open(sys.argv[1], "w") as f:
    f.write(json.dumps({"type": "assistant", "message": {"id": "m1", "role": "assistant", "content": [
        {"type": "tool_use", "name": "Bash", "input": {"command": "true", "run_in_background": True}},
        {"type": "text", "text": "x" * (9 * 1024 * 1024)},
        {"type": "text", "text": "[WAITING_FOR_PTY]"},
    ]}}) + "\n")
PY
  run timeout 20 bash "${SCRIPT}" --transcript "${t}"
  assert_success
  [ ! -s "${HERDR_CALLS}" ]
}
