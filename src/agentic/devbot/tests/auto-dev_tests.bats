#!/usr/bin/env bats
# =============================================================================
# src/agentic/devbot/tests/auto-dev_tests.bats
# Guards the auto-dev command's contract: it refines a task with an
# open outcome once up front, follows whichever workflow is in use,
# skips the check-ins, and stops one step before the merge — while carrying
# the pull-request review loop's mechanics.
# =============================================================================

setup() {
  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  COMMAND="$MODULE_DIR/commands/auto-dev.md"
  # Prose wraps and is indented: grep each assertion against one flattened line.
  FLAT="$BATS_TEST_TMPDIR/command-flat.md"
  tr '\n' ' ' < "$COMMAND" | tr -s ' ' > "$FLAT"
}

@test "command frontmatter names devbot:auto-dev" {
  run sed -n '1,4p' "$COMMAND"
  [ "$status" -eq 0 ]
  [[ "$output" == *"name: devbot:auto-dev"* ]]
}

@test "command takes the whole argument, so a task can be given inline" {
  grep -q '\$ARGUMENTS' "$COMMAND"
  ! grep -q 'Task: \$1' "$COMMAND"
}

@test "command resolves a path, a URL and inline text as the task" {
  grep -qi 'file path is read' "$FLAT"
  grep -qi 'URL is' "$FLAT"
  grep -qi 'anything else is taken as the task' "$FLAT"
}

@test "no argument asks for the task immediately" {
  grep -q 'With no argument at all, ask for the task before doing anything else' "$FLAT"
  grep -qF 'Understood, what is the task?' "$FLAT"
  # The ask stops the run until the user answers.
  grep -q 'and stop, waiting for the reply' "$FLAT"
  # The question names any assignment in progress so "continue" can resume it.
  grep -q 'when an assignment is already in progress in this session, name it' "$FLAT"
  grep -q 'so the user can answer with `continue`' "$FLAT"
  grep -q 'A `continue` resumes that assignment from where it stopped' "$FLAT"
  # Cold session: a stray continue re-asks; anything else is the task itself.
  grep -q 'with no assignment in progress it is answered by asking again and stopping, waiting for the reply' "$FLAT"
  grep -q 'any other answer is the task, resolved exactly as an argument would have been, Jira key included' "$FLAT"
  # Uncommitted work corroborates, it never defines the assignment.
  grep -q 'corroborate that the assignment is the same one' "$FLAT"
  grep -q 'never adopt or discard them' "$FLAT"
}

@test "command refines an underspecified task once, before any work" {
  # Ordering, not just existence: refinement has to be the step before the workflow.
  refine_line="$(grep -n '^2\. \*\*Refine' "$COMMAND" | cut -d: -f1)"
  workflow_line="$(grep -n '^3\. \*\*Load the workflow' "$COMMAND" | cut -d: -f1)"
  [ -n "$refine_line" ] && [ -n "$workflow_line" ]
  [ "$refine_line" -lt "$workflow_line" ]
  ! grep -q '^2\. \*\*Load the workflow' "$COMMAND"
}

@test "command gates the refinement on an open outcome" {
  grep -qi 'refine when the task leaves the outcome open' "$FLAT"
  grep -q 'more than one plausible reading of what to build' "$FLAT"
  grep -q 'no acceptance criteria derivable' "$FLAT"
  # A contract, architecture or migration change confirms the restate even with a spec.
  grep -q 'a public contract, the architecture or a data migration confirms the restate' "$FLAT"
}

@test "command skips the refinement when any skip condition holds" {
  grep -q 'Skip it when any of these holds' "$FLAT"
  grep -q 'resuming work already in progress' "$FLAT"
  grep -q 'the task is already a written spec' "$FLAT"
  grep -q 'one unambiguous, well-scoped change' "$FLAT"
}

@test "command refines through the grilling and interview-me skills" {
  grep -qi 'load the `grilling` and `interview-me`' "$FLAT"
  # grilling's round loop survives: rounds repeat until the frontier is empty.
  grep -q 'one batched round at a time until it is empty' "$FLAT"
  grep -q 'Outcome / User / Why now / Success / Constraint / Out of scope' "$FLAT"
  grep -q 'silence is not confirmation' "$FLAT"
  grep -q 'no human to answer, stop and report the blocker' "$FLAT"
  # The named exception: batched cadence and the non-interactive rule's scope.
  grep -q "takes \`grilling\`'s batched cadence" "$FLAT"
  grep -q 'covers the autonomous phase that follows, not this round' "$FLAT"
}

@test "refinement is the run's only planned pause" {
  grep -q "the run's only planned pause" "$FLAT"
  grep -q "this step is the run's DEFINE" "$FLAT"
  grep -q 'carried into the todo list when that list is created' "$FLAT"
  # The emergency stops survive: the check-in step defers to step 2 and adds its own.
  grep -q 'Stop only where step 2 or the workflow itself says to stop' "$FLAT"
}

@test "command follows the workflow in use, never a hard-coded one" {
  grep -q 'Workflows section of `devbot:software-development`' "$FLAT"
  grep -q 'the workflow it selects for this run' "$FLAT"
  grep -q 'an explicit instruction in this command wins' "$FLAT"
  grep -q "the project's \`workflow\` configuration" "$FLAT"
  # A newer workflow must not require editing this command.
  ! grep -q 'Follow the `worktrees` workflow' "$FLAT"
  ! grep -q 'Follow the `trunk` workflow' "$FLAT"
}

@test "command skips the workflow's check-ins" {
  grep -q 'the workflow mandates a check-in after every step' "$FLAT"
  grep -q 'This run does not' "$FLAT"
  grep -q 'continue straight into the next one' "$FLAT"
}

@test "command resumes where the workflow's progress assessment sends it" {
  # The resume matrix lives in the skill now; the command inherits it.
  grep -q 'Follow the selected workflow' "$FLAT"
  ! grep -q 'Assess progress' "$FLAT"
  ! grep -q 'git status --porcelain' "$FLAT"
}

@test "command does the BUILD bookkeeping before the first edit" {
  # Work that starts and never promotes its work item leaves the vault claiming
  # nothing happened: the step is part of the run, not of the interactive flow.
  grep -q 'entering BUILD, do its bookkeeping' "$FLAT"
  grep -q 'before the first edit' "$FLAT"
  # Archiving is the finish flow's, because this run ends at the hand-back.
  grep -q 'Archiving the work item stays with the finish flow' "$FLAT"
}

@test "bookkeeping matches the lifecycle's own rules" {
  # The root is the epic's when the item is nested, and a rootless run creates
  # its item straight into active/ — never in todo/ waiting for a move.
  grep -q 'the top-level folder directly under' "$FLAT"
  grep -q 'enclosing epic' "$FLAT"
  grep -q "work-item-promote" "$FLAT"
  grep -q 'travel with it' "$FLAT"
  grep -q 'creates one with the `work-item-create` tool' "$FLAT"
  grep -q 'never left in `todo/`' "$FLAT"
  # Skills load before the list they govern, in the lifecycle's order.
  grep -q "the stage.s context skills" "$FLAT"
  grep -q 'Loaded before the list' "$FLAT"
  # The list is required even when refinement was skipped, and carries its own
  # shape: one item in progress, kept current.
  grep -q 'the todo list' "$FLAT"
  grep -q 'exactly one item' "$FLAT"
  grep -q 'kept' "$FLAT"
  grep -q 'refinement was skipped' "$FLAT"
  # The vault paths are the lifecycle's own, spelled from the devbot dir.
  grep -q '<devbot_dir>/memory/work/todo/' "$FLAT"
  grep -q '<devbot_dir>/memory/work/active/' "$FLAT"
  # The Jira step must not ask for insights a skipped refinement never produced.
  grep -q 'when the run refined' "$FLAT"
}

@test "bookkeeping lists skills before the list it governs" {
  # Order is the contract: the flattened prose is read by position, and the
  # skills clause must precede the todo-list one, as the lifecycle orders them.
  # Anchored on the bullets themselves: "the todo list" is also named earlier,
  # in the refinement step, and that mention is not the one under test.
  skills_line="$(grep -bo 'the stage.s context skills' "$FLAT" | head -1 | cut -d: -f1)"
  list_line="$(grep -bo 'the todo list' "$FLAT" | tail -1 | cut -d: -f1)"
  [ -n "$skills_line" ] && [ -n "$list_line" ]
  [ "$skills_line" -lt "$list_line" ]
}

@test "command stops one step before the merge, for either workflow" {
  grep -q 'the stage just before merging to the default branch' "$FLAT"
  grep -q 'an open pull request whose review loop is clean' "$FLAT"
  grep -q 'the push still pending' "$FLAT"
  grep -q 'Never merge a pull request' "$FLAT"
  grep -q 'never push the default branch' "$FLAT"
}

@test "command's hand-back reports a pull request with its URL" {
  grep -q 'a pull request is always reported with its URL' "$FLAT"
  grep -q 'devbot:gh-create-pr' "$FLAT"
  # ...and never by a bare number.
  ! grep -qE '(PR|pull request) ?#[0-9]+' "$FLAT"
}

@test "command delegates the review-loop mechanics to devbot:gh-review-loop" {
  grep -q 'devbot:gh-review-loop' "$FLAT"
  # The mechanics themselves live in the skill, not here.
  ! grep -q 'requestReviews' "$COMMAND"
  ! grep -q 'pull_request_review_id' "$COMMAND"
}

@test "review loop is scoped to workflows that open a pull request" {
  grep -q '^## Review loop (when the workflow opens a pull request)' "$COMMAND"
}
