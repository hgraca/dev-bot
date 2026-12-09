#!/usr/bin/env bats
# =============================================================================
# src/agentic/dev/tests/full-review-loop_tests.bats
# Guards the full-review-loop command: local loop, pull request, host review,
# squash, then the publish — GitHub Copilot named as the shipped
# example, not a requirement, because the git host may be another one.
#
# Two rules keep these assertions honest:
#   - Anchor to the step or table row that carries the rule. Matching the whole
#     flattened file lets a regression sit in one place while the same phrase
#     survives in another.
#   - Match the behaviour, not the sentence. A correct reword must pass; a rule
#     deleted, inverted or weakened must fail.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  COMMAND="$MODULE_DIR/commands/full-review-loop.md"
  # Prose wraps: grep each assertion against one flattened line.
  FLAT="$BATS_TEST_TMPDIR/command-flat.md"
  tr '\n' ' ' < "$COMMAND" | tr -s ' ' > "$FLAT"

  local n
  for n in 1 2 3 4 5 6 7; do
    step_flat "$n" > "$BATS_TEST_TMPDIR/step$n"
  done
  STEP1="$BATS_TEST_TMPDIR/step1"
  STEP3="$BATS_TEST_TMPDIR/step3"
  STEP4="$BATS_TEST_TMPDIR/step4"
  STEP5="$BATS_TEST_TMPDIR/step5"
  STEP6="$BATS_TEST_TMPDIR/step6"
  STEP7="$BATS_TEST_TMPDIR/step7"

  UNATTENDED="$BATS_TEST_TMPDIR/unattended"
  section_flat 'Unattended' > "$UNATTENDED"
  UNATTENDED_RAW="$BATS_TEST_TMPDIR/unattended.raw"
  section_raw 'Unattended' > "$UNATTENDED_RAW"

  STOPPING="$BATS_TEST_TMPDIR/stopping"
  section_flat 'Stopping early' > "$STOPPING"

  MUST="$BATS_TEST_TMPDIR/must"
  section_flat 'Must not' > "$MUST"
}

# The vocabulary that turns a step or an answer into a pause. One list, used by
# both sweeps, so a wording the table test advertises cannot be one the step
# test forbids.
WAIT_VOCAB='wait|approv|\bask(s|ed|ing)?\b|until they answer|sign(s|ed|ing)?[ -]?off|\byes\b|check in|confirm with|agrees?'

# Body of a `## <heading>` section, up to the next `## `, as written.
section_raw() {
  awk -v h="## $1" '
    $0 == h      { on = 1; next }
    on && /^## / { exit }
    on           { print }
  ' "$COMMAND"
}

section_flat() {
  section_raw "$1" | tr '\n' ' ' | tr -s ' '
}

# Body of numbered step <n>, up to step <n+1> or the next `## ` heading.
step_flat() {
  awk -v n="$1" '
    $0 ~ "^" n "\. \*\*"            { on = 1 }
    on && $0 ~ "^" (n + 1) "\. \*\*" { exit }
    on && /^## /                    { exit }
    on                              { print }
  ' "$COMMAND" | tr '\n' ' ' | tr -s ' '
}

# One row of the Unattended table: `table_row <skill>`, printed as written.
table_row() {
  grep -F "| \`$1\`" "$UNATTENDED_RAW" | head -1
}

# One cell of that row: `table_cell <skill> <2 = gate | 3 = answer>`. Cells are
# checked separately so a swap between rows cannot pass on a shared word.
table_cell() {
  table_row "$1" | awk -F'|' -v c="$2" '{ v = $(c + 1); gsub(/^ +| +$/, "", v); print v }'
}

@test "command declares its frontmatter name" {
  run sed -n '1,4p' "$COMMAND"
  assert_success
  assert_output --partial "name: devbot:full-review-loop"
}

@test "command chains the generic loop with both adapters" {
  local needle
  for needle in 'devbot:review-loop' 'devbot:gh-create-pr' 'devbot:gh-review-loop' '`@reviewer`'; do
    run grep -qF "$needle" "$FLAT"
    assert_success
  done
}

@test "GitHub Copilot is the shipped example, not a requirement" {
  run grep -q 'shipped adapters' "$FLAT"
  assert_success
  run grep -qiE 'gitlab|bitbucket' "$FLAT"
  assert_success
  run grep -q 'Never invent' "$FLAT"
  assert_success
}

@test "the local loop and its squash come before the pull request" {
  local local_line squash_line request_line remote_line handback_line
  local_line="$(grep -n 'Local loop' "$COMMAND" | cut -d: -f1 | head -1)"
  squash_line="$(grep -n '\*\*Squash\*\*' "$COMMAND" | cut -d: -f1 | head -1)"
  request_line="$(grep -n '\*\*Pull request\*\*' "$COMMAND" | cut -d: -f1 | head -1)"
  remote_line="$(grep -n 'Remote loop' "$COMMAND" | cut -d: -f1 | head -1)"
  handback_line="$(grep -n '\*\*Publish\*\*' "$COMMAND" | cut -d: -f1 | head -1)"

  [ -n "$local_line" ] && [ -n "$squash_line" ] && [ -n "$request_line" ]
  [ -n "$remote_line" ] && [ -n "$handback_line" ]
  [ "$local_line" -lt "$squash_line" ]
  [ "$squash_line" -lt "$request_line" ]
  [ "$request_line" -lt "$remote_line" ]
  [ "$remote_line" -lt "$handback_line" ]
}

@test "step 7 publishes the squash and the command never merges" {
  # The tool is the route when the project allows it; the lease and the command
  # are the fallback. Either way the effort level cannot be set from the CLI, so
  # the hand-back carries it.
  run grep -q -- '--force-with-lease' "$STEP7"
  assert_success
  run grep -q 'git-force-push' "$STEP7"
  assert_success
  run grep -Eq 'Do not merge|never merge' "$MUST"
  assert_success
  run grep -Eqi 'effort' "$STEP7"
  assert_success
}

@test "both loop steps stop before the skill's own Finish" {
  # The command owns the two squashes; a step that lets review-loop finish
  # squashes and hands over a second time. Asserted per step, so parking the
  # phrase twice in step 1 cannot satisfy it.
  run grep -Eq 'stop (it )?before its Finish' "$STEP1"
  assert_success
  run grep -Eq 'stop (it )?before its Finish' "$STEP5"
  assert_success
}

@test "the Unattended table binds every gate to its answer" {
  [ -s "$UNATTENDED_RAW" ]
  local gate answer
  # Both cells of each row are checked, so neither an answer moved to another
  # row nor a gate swapped with a neighbour can pass.

  gate="$(table_cell devbot:software-development 2)"
  answer="$(table_cell devbot:software-development 3)"
  printf '%s\n' "$gate" | grep -qi 'check-in'
  printf '%s\n' "$answer" | grep -Eqi 'unasked|step 1'

  gate="$(table_cell devbot:git-fixup-commits 2)"
  answer="$(table_cell devbot:git-fixup-commits 3)"
  printf '%s\n' "$gate" | grep -Eqi 'plan|wait'
  # "plan" alone also sits in the gate cell; the answer must say what is done.
  printf '%s\n' "$answer" | grep -qi 'apply'

  gate="$(table_cell devbot:gh-create-pr 2)"
  answer="$(table_cell devbot:gh-create-pr 3)"
  # Step 8 is no longer a gate: it runs by default for every caller.
  run grep -q '8' <<< "$gate"
  [ "$status" -ne 0 ]
  # The default is taken over by step 5 — requested and driven there, not skipped.
  printf '%s\n' "$answer" | grep -Eqi 'step 5'
  printf '%s\n' "$answer" | grep -Eqi 'request'

  gate="$(table_cell devbot:review-loop 2)"
  answer="$(table_cell devbot:review-loop 3)"
  printf '%s\n' "$gate" | grep -Eqi 'finish|terminal|squash and the handover|squash and handover'
  # review-loop's Finish is owned by 3+4 locally and 6+7 remotely: all four
  # numbers in the answer cell.
  local d
  for d in 3 4 6 7; do
    printf '%s\n' "$answer" | grep -q "$d"
  done

  gate="$(table_cell devbot:gh-review-loop 2)"
  answer="$(table_cell devbot:gh-review-loop 3)"
  printf '%s\n' "$gate" | grep -Eqi 'effort'
  printf '%s\n' "$answer" | grep -Eqi 'level|effort'
}

@test "no answer cell asks the user anything" {
  # Presence alone is not enough: an answer can name the right subject and
  # still reinstate the pause. The wait vocabulary is banned from every answer.
  local skill answer
  for skill in devbot:software-development devbot:git-fixup-commits devbot:gh-create-pr \
    devbot:review-loop devbot:gh-review-loop; do
    answer="$(table_cell "$skill" 3)"
    [ -n "$answer" ]
    # "unasked" is the point of the cell; a request is not.
    run grep -Eqi "$WAIT_VOCAB" <<< "$answer"
    assert_failure 1
  done
}

@test "the table's licence is scoped, not blanket" {
  # It must not grant exemptions the command's own steps refuse: @code-reviewer
  # (step 1 names @reviewer) and request-the-loop-by-default (step 4 says "not
  # here"). A blanket "takes the same exemption everywhere" reads as both.
  run grep -q 'devbot:auto-dev' "$UNATTENDED"
  assert_success
  run grep -Eq 'not a general one|the whole licence|does not apply to it' "$UNATTENDED"
  assert_success
  run grep -qi 'code-reviewer' "$UNATTENDED"
  assert_success
  # The retired blanket sentence must not come back.
  run grep -qi 'everywhere' "$UNATTENDED"
  assert_failure 1
}

@test "the pull request step answers gh-create-pr's round itself" {
  run grep -Eqi 'local review (is|has been|was)|already made' "$STEP4"
  assert_success
  run grep -q '@me' "$STEP4"
  assert_success
  run grep -Eqi 'ready for review|not a draft|ready, not draft' "$STEP4"
  assert_success
  run grep -Eqi 'ticket' "$STEP4"
  assert_success
  run grep -Eqi 'branch name' "$STEP4"
  assert_success
}

@test "step 4 stops at the URL and starts no Copilot loop" {
  # gh-create-pr's step 8 runs by default; this command takes it over at step 5,
  # so the request and the loop happen once and the squash order holds.
  run grep -Eqi 'URL' "$STEP4"
  assert_success
  run grep -q 'step 5' "$STEP4"
  assert_success
  # Neither the adapter nor any way of running it belongs in this step.
  local banned
  for banned in 'devbot:gh-review-loop' 'squash' 'request the' 'run the loop' \
    'run it' 'until clean' 'to its Finish'; do
    run grep -qF "$banned" "$STEP4"
    assert_failure 1
  done
}

@test "step 4 states the plan in gh-create-pr's terms" {
  run grep -Eqi 'base' "$STEP4"
  assert_success
  run grep -Eqi 'head' "$STEP4"
  assert_success
  run grep -Eqi 'branch is pushed|pushed first' "$STEP4"
  assert_success
  run grep -Eqi 'ready or draft|ready/draft' "$STEP4"
  assert_success
}

@test "step 4 recovers a failed assignment instead of dying on it" {
  # gh-pr-open exits 1 with the PR created when only the assignee failed.
  run grep -Eqi 'retry' "$STEP4"
  assert_success
  run grep -q -- '--add-assignee @me' "$STEP4"
  assert_success
  run grep -Eq 'not optional|required' "$STEP4"
  assert_success
  run grep -qi 'recreate' "$STEP4"
  assert_success
}

@test "the pull request is always assigned to me" {
  run grep -q '@me' "$STEP4"
  assert_success
  run grep -Ei 'Do not assign' "$MUST" > /dev/null
  assert_success
  run grep -F '@me' "$MUST"
  assert_success
}

@test "no step asks for approval or waits for an answer" {
  # The whole point of the command: any reworded wait reintroduces the pause.
  local f
  for f in "$STEP1" "$BATS_TEST_TMPDIR/step2" "$STEP3" "$STEP4" "$STEP5" "$STEP6" "$STEP7"; do
    run grep -Eqi "$WAIT_VOCAB" "$f"
    assert_failure 1
  done
  run grep -q 'Nobody is asked for a yes' "$UNATTENDED"
  assert_success
  run grep -Eq 'Do not ask for the approval|Do not (wait|ask)' "$MUST"
  assert_success
}

@test "both squashes apply their plan without waiting" {
  local step
  for step in "$STEP3" "$STEP6"; do
    run grep -qF 'GIT_SEQUENCE_EDITOR=:' "$step"
    assert_success
    run grep -Eqi 'print the|show the' "$step"
    assert_success
  done
}

@test "a blocker stops the run instead of being improvised around" {
  [ -s "$STOPPING" ]
  local needle
  for needle in 'CONFLICTING' 'unreachable host' 'cannot be fixed without a decision' \
    'does not name is a stop'; do
    run grep -qF "$needle" "$STOPPING"
    assert_success
  done
  # Both legs of the loop's timeout: the review wait and the merge-state gate.
  run grep -Eqi 'merge.state|either leg|both legs' "$STOPPING"
  assert_success
  run grep -q 'Unattended is not a licence to guess' "$UNATTENDED"
  assert_success
}

@test "the resume rule requires the local squash to be published" {
  local tail
  tail="$(awk '/^When an \*\*open\*\* pull request already exists/{on=1} on' "$COMMAND" |
    tr '\n' ' ' | tr -s ' ')"
  [ -n "$tail" ]
  printf '%s\n' "$tail" | grep -qF 'origin/<branch>` is absent or equal to the local head'
  printf '%s\n' "$tail" | grep -Eq 'unpublished squash|squash.*published'
  printf '%s\n' "$tail" | grep -qi 'resume'
  # The third remote state — a head ahead of the local one — is named too.
  printf '%s\n' "$tail" | grep -qi 'ahead'
}

@test "the fixup-push prohibition is scoped to the local loop" {
  # A blanket ban would stop the remote loop converging: the reviewer sees
  # only pushed commits, so its fixups must be pushed and squashed at the end.
  run grep -q "Do not push the local loop's" "$MUST"
  assert_success
  run grep -q 'The remote loop does push its fixups' "$MUST"
  assert_success
}

@test "no exclamation mark sits directly before a backtick" {
  # The harness runs !`cmd` inline in a command file, so a code span
  # ending in "fixup!" executed the prose after it as shell.
  run grep -nF '!`' "$COMMAND"
  assert_failure 1
}
