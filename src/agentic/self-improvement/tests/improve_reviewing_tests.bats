#!/usr/bin/env bats
# =============================================================================
# src/agentic/self-improvement/tests/improve_reviewing_tests.bats
# Guards the rules the improve-reviewing skill owns: the final consistency pass
# over the changed files before publishing, unattended publishing in the finish
# flow, and the one canonical pull request every session appends to instead of
# opening a second.
# Assertions are scoped to the step that carries each rule, so a reworded-but-
# correct file passes and a rule deleted or weakened fails.
# =============================================================================

# Body of a `### <heading>` step, up to the next heading, flattened to one line.
step_flat() {
  awk -v h="### $2" '
    $0 == h            { on = 1; next }
    on && /^##/        { exit }
    on                 { print }
  ' "$1" | tr '\n' ' ' | tr -s ' '
}

setup() {
  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  SKILL="$MODULE_DIR/skills/improve-reviewing/SKILL.md"

  PASS="$(step_flat "$SKILL" '5. Final pass over the changed files')"
  PUBLISH="$(step_flat "$SKILL" '6. Publish')"
  SETUP="$(step_flat "$SKILL" '3. Pick the branch')"
  REPORT="$(step_flat "$SKILL" '7. Report')"
}

@test "skill carries a final pass step before publishing" {
  [ -n "$PASS" ]
  [ -n "$PUBLISH" ]
  # The pass must come first, or it cannot clean what it publishes.
  local pass_line publish_line
  pass_line="$(grep -n '^### 5\. Final pass over the changed files' "$SKILL" | cut -d: -f1)"
  publish_line="$(grep -n '^### 6\. Publish$' "$SKILL" | cut -d: -f1)"
  [ "${pass_line:-0}" -lt "${publish_line:-0}" ]
}

@test "final pass names every defect class it removes" {
  printf '%s\n' "$PASS" | grep -qi 'inconsisten'
  printf '%s\n' "$PASS" | grep -qi 'redundan'
  printf '%s\n' "$PASS" | grep -qi 'duplicat'
  printf '%s\n' "$PASS" | grep -qi 'ambiguit'
}

@test "final pass re-reads every touched file and renumbers what it merges" {
  printf '%s\n' "$PASS" | grep -qiF 'every file the change touched'
  printf '%s\n' "$PASS" | grep -qiF 'Renumber'
  # Tidying must never drop a check.
  printf '%s\n' "$PASS" | grep -qF 'Keep every property'
}

@test "the pull request title is fixed, not composed from the gaps" {
  # The literal also appears in the title lookup, so pin the specification itself.
  grep -A3 '^The title is fixed:' "$SKILL" | grep -qF 'chore(improve-reviews): improve review skill'
  printf '%s\n' "$PUBLISH" | grep -qF 'does not restate the gaps'
}

@test "an existing standing pull request is appended to, never duplicated" {
  printf '%s\n' "$SETUP" | grep -qiF 'this session opens no pull request of its own'
  printf '%s\n' "$PUBLISH" | grep -qF 'step 3 selected'
}

@test "more than one standing pull request is reported, never guessed" {
  printf '%s\n' "$SETUP" | grep -qF 'prints more than one'
  printf '%s\n' "$SETUP" | grep -qF 'do not guess'
  printf '%s\n' "$SETUP" | grep -qF 'the finish flow does not wait for that answer'
  # A collision ends the run: no branch, no publish.
  printf '%s\n' "$SETUP" | grep -qF 'nothing is published'
}

@test "the finish flow publishes without a confirmation" {
  printf '%s\n' "$PUBLISH" | grep -qF 'publish directly'
  printf '%s\n' "$PUBLISH" | grep -qF 'wrap-up is unattended'
}

@test "the standalone invocation still asks once before publishing" {
  printf '%s\n' "$PUBLISH" | grep -qF 'On a standalone invocation'
  printf '%s\n' "$PUBLISH" | grep -qF 'ask once'
  printf '%s\n' "$PUBLISH" | grep -qF 'stop there'
}

@test "the standing lookup matches the title exactly, never through search syntax" {
  printf '%s\n' "$SETUP" | grep -qF 'select(.title =='
  # The default page hides a standing PR beyond it.
  printf '%s\n' "$SETUP" | grep -qF -- '--limit 200'
  printf '%s\n' "$SETUP" | grep -qF 'never through `--search`'
}

@test "a standing pull request over 10 commits is reported with a merge recommendation" {
  printf '%s\n' "$REPORT" | grep -qF 'greater than 10'
  printf '%s\n' "$REPORT" | grep -qF 'recommend merging'
}

@test "the publish step names the typed call and the checkout it acts on" {
  printf '%s\n' "$PUBLISH" | grep -qF 'gh-pr-open --type review-improvement'
  printf '%s\n' "$PUBLISH" | grep -qF -- '--cwd'
}

@test "the skill points at git-worktrees instead of listing its subcommands" {
  # The tool's own surface stays in its skill: the step keeps only the one action
  # git-worktrees does not cover, so the two cannot drift.
  grep -qF 'devbot:git-worktrees' "$SKILL"
  local sub
  for sub in 'worktree.sh remove' 'worktree.sh push' '--no-track'; do
    # `--` or grep reads the leading dash as an option and the check never runs.
    run grep -qF -- "$sub" "$SKILL"
    [ "$status" -ne 0 ]
  done
}

@test "each gap is routed to the owner that carries it" {
  # The gap and its owner on one row: a swapped or collapsed table fails, which a
  # mere presence check over the whole file would not notice.
  local row
  row="$(grep -E '^\|.*inspects and flags.*\|' "$SKILL")"
  printf '%s\n' "$row" | grep -qF 'src/agentic/devteam/skills/review-implementation/SKILL.md'
  row="$(grep -E '^\|.*behaviour.*\|' "$SKILL")"
  printf '%s\n' "$row" | grep -qF 'src/agentic/devteam/agents/reviewer.md'
  row="$(grep -E '^\|.*loop.*runs.*\|' "$SKILL")"
  printf '%s\n' "$row" | grep -qF 'review-loop'
  # Every body row, not a sample: an unowned or fourth row fails here.
  found=0
  bad=0
  while IFS= read -r row; do
    owner="$(printf '%s' "$row" | awk -F'|' '{print $3}' | sed 's/`//g; s/^ *//; s/ *$//')"
    case "$owner" in
      'src/agentic/devteam/skills/review-implementation/SKILL.md' \
        | 'src/agentic/devteam/agents/reviewer.md' \
        | 'review-loop, gh-review-loop or gh-create-pr') ;;
      *) echo "row has no known owner: $owner" >&2; bad=1 ;;
    esac
    found=$((found + 1))
  done < <(grep -E '^\|' "$SKILL" | grep -vE '^\| (Gap|---)')
  [ "$bad" -eq 0 ]
  [ "$found" -eq 3 ]
}
