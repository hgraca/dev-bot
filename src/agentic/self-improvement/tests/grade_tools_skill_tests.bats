#!/usr/bin/env bats
# Tests for the grade-tools skill text — the parts no script can enforce.
#
# The recorder is covered by test_record_grades.py; these assert that the
# instructions still ask for the delegation record at all.

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  SKILL="$MODULE_DIR/skills/grade-tools/SKILL.md"
}

@test "skill file exists" { [ -f "$SKILL" ]; }

@test "the skill documents the delegation record" {
  run grep -F -- 'agent-delegations.csv' "$SKILL"
  assert_success
}

@test "the skill tells the primary to grade the subagents it used" {
  run grep -F -- 'Grade every first-party subagent the slice delegated to' "$SKILL"
  assert_success
}

@test "the skill forbids a self-grade" {
  run grep -F -- 'a self-grade is the one' "$SKILL"
  assert_success
}

@test "the skill accepts only first-party subagent names" {
  run grep -F -- 'first-party subagent is accepted' "$SKILL"
  assert_success
}

@test "the skill asks for the cause, not only the verdict" {
  run grep -F -- 'Write the cause, not the verdict' "$SKILL"
  assert_success
}

@test "the skill says the duration is measured, not judged" {
  run grep -F -- 'The duration is measured, not judged' "$SKILL"
  assert_success
}

@test "the skill grades from the subagent's own handover" {
  run grep -F -- "The subagent's own handover is the evidence" "$SKILL"
  assert_success
}
