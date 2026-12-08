#!/usr/bin/env bats
# Tests for the agent-communication module (CLI tool + skill).

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  TOOL="$MODULE_DIR/tools/agent-communication.mcp.sh"
}

@test "tool exists" { [ -f "$TOOL" ]; }

@test "tool self-describes via mcp-meta" {
  run grep -q 'mcp-meta' "$TOOL"
  assert_success
}

@test "skill file exists" { [ -f "$MODULE_DIR/skills/SKILL.md" ]; }

@test "skill file has canonical markers" {
  run grep -q '\[FINISHED\]' "$MODULE_DIR/skills/SKILL.md"
  assert_success
}

@test "skill file defines the [WAITING_FOR_PTY] turn-ender marker" {
  run grep -q '\[WAITING_FOR_PTY\]' "$MODULE_DIR/skills/SKILL.md"
  assert_success
}

@test "the finish flow ends on the reviewer improvement, gated on a review loop" {
  # The step is instruction text: nothing else can prove it survives an edit.
  # One match, so removing the gate or moving the step cannot stay green.
  local skill="$MODULE_DIR/skills/SKILL.md"

  run grep -F -- '— only when the session ran a code review loop — the `devbot:improve-reviewing` skill, then end with `[FINISHED]`' "$skill"
  assert_success
}

@test "the finish flow publishes the captured notes as a standing pull request" {
  local skill="$MODULE_DIR/skills/SKILL.md"

  run grep -F -- 'hands the captured notes to `devbot:commit-memories`' "$skill"
  assert_success
}

@test "both primary profiles publish the memory notes through commit-memories" {
  local rel path
  for rel in devbot/agents/devbot.md devteam/agents/teamlead.md; do
    path="$MODULE_DIR/../$rel"
    [ -f "$path" ] || continue
    run grep -q 'commit-memories' "$path"
    assert_success
  done
}

@test "the [WAITING_FOR_PTY] row states its precondition in both tables" {
  # The row is what a message-phrasing agent reads; pin it, not the prose.
  local skill="$MODULE_DIR/skills/SKILL.md"
  local profile="$MODULE_DIR/../devbot/agents/devbot.md"

  run grep -E '^\| *`\[WAITING_FOR_PTY\]`' "$skill"
  assert_success
  assert_output --partial 'wait you started'

  [ -f "$profile" ] || skip "the devbot profile is not installed here"
  run grep -E '^\| *`\[WAITING_FOR_PTY\]`' "$profile"
  assert_success
  assert_output --partial 'wait you started'

  # Both tables enumerate the same markers.
  local a b
  a="$(sed -nE 's/^\| *`\[([A-Z_]+)\]`.*/\1/p' "$skill")"
  b="$(sed -nE 's/^\| *`\[([A-Z_]+)\]`.*/\1/p' "$profile")"
  [ -n "$a" ]
  [ "$a" = "$b" ]
}

@test "the [WAITING_FOR_SUBAGENT] row states its precondition in both tables" {
  # A delegating turn is a pause too: the row is what the agent reads before
  # ending on it, so the precondition is pinned, not the prose around it.
  local skill="$MODULE_DIR/skills/SKILL.md"
  local profile="$MODULE_DIR/../devbot/agents/devbot.md"

  run grep -E '^\| *`\[WAITING_FOR_SUBAGENT\]`' "$skill"
  assert_success
  assert_output --partial 'delegation you started'

  [ -f "$profile" ] || skip "the devbot profile is not installed here"
  run grep -E '^\| *`\[WAITING_FOR_SUBAGENT\]`' "$profile"
  assert_success
  assert_output --partial 'delegation you started'
}

@test "both primary profiles require the wait to have started" {
  local rel path
  for rel in devbot/agents/devbot.md devteam/agents/teamlead.md; do
    path="$MODULE_DIR/../$rel"
    [ -f "$path" ] || continue
    run grep -q 'Confirm the wait actually started' "$path"
    assert_success
    # CI and review waits have one route, and the profile names it.
    run grep -q 'gh-pr-watch' "$path"
    assert_success
  done
}

@test "both paused-marker label tables agree" {
  # The Stop hook cannot import the TS lib, so the two tables are compared here.
  local ts="$MODULE_DIR/lib/herdr-report.ts"
  local sh="$MODULE_DIR/tools/claudecode-idle.sh"
  local a b
  a="$(sed -nE '/const PAUSED_LABEL/,/^}/ s/^ *([A-Z_]+): "(.*)",$/\1=\2/p' "$ts")"
  b="$(sed -nE 's/^ *([A-Z_]+)\) LABEL="(.*)" ;;$/\1=\2/p' "$sh")"
  [ -n "$a" ]
  [ "$a" = "$b" ]
}

@test "the subagent handover block is defined with all three lines" {
  # Instruction text: the three labels are the contract the delegator grades from.
  local skill="$MODULE_DIR/skills/SKILL.md"
  run grep -F -- '## Handover (subagent)' "$skill"
  assert_success
  local field
  for field in 'worked:' 'friction:' 'needed:'; do
    run grep -F -- "$field" "$skill"
    assert_success
  done
}

@test "every first-party subagent ends its report with the handover block" {
  # Derived from the agent frontmatter, not a hand-kept list: a new subagent is
  # covered the moment it declares `mode: subagent`.
  local fleet="$MODULE_DIR/../"
  local found=0 path
  for path in "$fleet"*/agents/*.md; do
    [ -f "$path" ] || continue
    grep -q '^mode: subagent$' "$path" || continue
    found=$((found + 1))
    run grep -q 'End every completion report with the handover block' "$path"
    assert_success
  done
  [ "$found" -ge 10 ]
}

@test "the subagent finish flow forbids grading itself" {
  run grep -F -- 'You do not grade yourself' "$MODULE_DIR/skills/SKILL.md"
  assert_success
}

@test "the finish flow grades subagents and not only tools" {
  run grep -F -- '(tool and subagent quality)' "$MODULE_DIR/skills/SKILL.md"
  assert_success
}
