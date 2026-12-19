#!/usr/bin/env bats
# =============================================================================
# src/agentic/git/tests/fixup_commits_tests.bats
# Guards the fixup contract across the files an agent lands on when a branch
# already has an open pull request: the deciding question is whether the
# target commit is reachable from the default branch, not whether it has been
# pushed. Assertions are scoped to the section that carries the rule, and the
# PR-stage commands are asserted by order, so a reworded-but-correct file
# passes and a reordered or unsafe one fails.
# =============================================================================

flatten() {
  tr '\n' ' ' < "$1" | tr -s ' '
}

# Body of a `## <heading>` section, up to the next `## `.
section() {
  awk -v h="## $2" '
    $0 == h      { on = 1; next }
    on && /^## / { exit }
    on           { print }
  ' "$1"
}

# Body of a `### <heading>` subsection, up to the next `### ` or `## `.
subsection() {
  awk -v h="### $2" '
    $0 == h                   { on = 1; next }
    on && (/^### / || /^## /) { exit }
    on                        { print }
  ' "$1"
}

# First line number in <text> matching <pattern>; empty when absent.
line_no() {
  printf '%s\n' "$1" | grep -nE "$2" | head -1 | cut -d: -f1
}

setup() {
  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  AGENTIC_DIR="$(cd "$MODULE_DIR/.." && pwd)"

  FIXUP="$MODULE_DIR/skills/git-fixup-commits/SKILL.md"
  COMMITS="$MODULE_DIR/skills/git-commits/SKILL.md"
  ATOMIC="$MODULE_DIR/skills/git-atomic-commits/SKILL.md"
  ADVANCED="$MODULE_DIR/skills/git-advanced-operations/SKILL.md"
  TAG="$MODULE_DIR/skills/git-tag/SKILL.md"
  WORKTREES="$MODULE_DIR/skills/git-worktrees/SKILL.md"
  COMMIT_CMD="$MODULE_DIR/commands/commit.md"
  CREATE_PR="$AGENTIC_DIR/github/skills/gh-create-pr/SKILL.md"
  CREATE_PR_CMD="$AGENTIC_DIR/github/commands/gh-create-pr.md"
  SOFTWARE_DEV="$AGENTIC_DIR/dev/skills/software-development/SKILL.md"
  DEV_AGENT="$AGENTIC_DIR/devbot/agents/devbot.md"
  REMEMBER="$AGENTIC_DIR/memory/skills/remember-session/SKILL.md"
  MEMORY_MGMT="$AGENTIC_DIR/memory/skills/memory-management/SKILL.md"
  COMMIT_MEMORIES="$AGENTIC_DIR/memory/skills/commit-memories/SKILL.md"
  REVIEW_LOOP="$AGENTIC_DIR/dev/skills/review-loop/SKILL.md"
  TEAMLEAD="$AGENTIC_DIR/devteam/agents/teamlead.md"
  AUTOBOT="$AGENTIC_DIR/jirabot/skills/jirabot-mode/SKILL.md"
  FULL_LOOP_CMD="$AGENTIC_DIR/dev/commands/full-review-loop.md"
  AUTO_DEV="$AGENTIC_DIR/devbot/commands/auto-dev.md"

  FIXUP_FLAT="$BATS_TEST_TMPDIR/fixup-flat.md"
  COMMITS_FLAT="$BATS_TEST_TMPDIR/commits-flat.md"
  ATOMIC_FLAT="$BATS_TEST_TMPDIR/atomic-flat.md"
  ADVANCED_FLAT="$BATS_TEST_TMPDIR/advanced-flat.md"
  TAG_FLAT="$BATS_TEST_TMPDIR/tag-flat.md"
  WORKTREES_FLAT="$BATS_TEST_TMPDIR/worktrees-flat.md"
  CREATE_PR_FLAT="$BATS_TEST_TMPDIR/create-pr-flat.md"
  SOFTWARE_DEV_FLAT="$BATS_TEST_TMPDIR/software-dev-flat.md"

  flatten "$FIXUP" > "$FIXUP_FLAT"
  flatten "$COMMITS" > "$COMMITS_FLAT"
  flatten "$ATOMIC" > "$ATOMIC_FLAT"
  flatten "$ADVANCED" > "$ADVANCED_FLAT"
  flatten "$TAG" > "$TAG_FLAT"
  flatten "$WORKTREES" > "$WORKTREES_FLAT"
  flatten "$CREATE_PR" > "$CREATE_PR_FLAT"
  flatten "$SOFTWARE_DEV" > "$SOFTWARE_DEV_FLAT"
  flatten "$REMEMBER" > "$BATS_TEST_TMPDIR/remember-flat.md"
  flatten "$MEMORY_MGMT" > "$BATS_TEST_TMPDIR/memory-mgmt-flat.md"
  flatten "$COMMIT_MEMORIES" > "$BATS_TEST_TMPDIR/commit-memories-flat.md"
  REMEMBER_FLAT="$BATS_TEST_TMPDIR/remember-flat.md"
  MEMORY_MGMT_FLAT="$BATS_TEST_TMPDIR/memory-mgmt-flat.md"
  COMMIT_MEMORIES_FLAT="$BATS_TEST_TMPDIR/commit-memories-flat.md"

  DEV_AGENT_FLAT="$BATS_TEST_TMPDIR/dev-agent-flat.md"
  REVIEW_LOOP_FLAT="$BATS_TEST_TMPDIR/review-loop-flat.md"
  TEAMLEAD_FLAT="$BATS_TEST_TMPDIR/teamlead-flat.md"
  AUTOBOT_FLAT="$BATS_TEST_TMPDIR/autobot-flat.md"
  FULL_LOOP_FLAT="$BATS_TEST_TMPDIR/full-loop-flat.md"
  AUTO_DEV_FLAT="$BATS_TEST_TMPDIR/auto-dev-flat.md"
  flatten "$DEV_AGENT" > "$DEV_AGENT_FLAT"
  flatten "$REVIEW_LOOP" > "$REVIEW_LOOP_FLAT"
  flatten "$TEAMLEAD" > "$TEAMLEAD_FLAT"
  flatten "$AUTOBOT" > "$AUTOBOT_FLAT"
  flatten "$FULL_LOOP_CMD" > "$FULL_LOOP_FLAT"
  flatten "$AUTO_DEV" > "$AUTO_DEV_FLAT"
}

@test "git-fixup-commits frontmatter names devbot:git-fixup-commits" {
  run sed -n '1,4p' "$FIXUP"
  [ "$status" -eq 0 ]
  [[ "$output" == *"name: devbot:git-fixup-commits"* ]]
}

@test "the choose table routes a commit unique to this branch to a fixup" {
  table="$(section "$FIXUP" 'Choose the right action first')"
  row="$(printf '%s\n' "$table" | grep 'unique to this branch')"
  [ -n "$row" ]
  [[ "$row" == *'--fixup=<sha>'* ]]
  ! printf '%s\n' "$row" | grep -qi 'unpushed'
  # Reachability, not "not on the default branch", decides: a sibling branch counts too.
  grep -qi 'neither the default branch nor any other branch' "$FIXUP_FLAT"
}

@test "pushed feature-branch commits are not a reason to prefer a follow-up commit" {
  scope="$(section "$FIXUP" 'Branch scope (MUST)')"
  printf '%s\n' "$scope" | grep -qi 'open pull request'
  ! printf '%s\n' "$scope" | grep -qi 'unpushed'
  ! grep -qi 'protected or shared branch' "$COMMITS_FLAT"
  grep -qi 'reachable from the default branch' "$COMMITS_FLAT"
}

@test "the fixup tool form warns that it stages whole files" {
  # The tool runs `git add -u` on the named paths, which widens the partial
  # stage step 2 asks for — the caveat has to sit beside the tool form.
  grep -qF 'stages whole files' "$FIXUP_FLAT"
  grep -qF 'git add -p' "$FIXUP_FLAT"
  grep -qF 'devbot tool git-commit --fixup <target-sha>' "$FIXUP_FLAT"
}

@test "the PR stage folds, verifies, then force-pushes in that order" {
  stage="$(section "$FIXUP" 'PR stage')"
  fold="$(line_no "$stage" 'autosquash')"
  verify="$(line_no "$stage" 'git log --oneline')"
  push="$(line_no "$stage" 'force-with-lease')"
  [ -n "$fold" ] && [ -n "$verify" ] && [ -n "$push" ]
  [ "$fold" -lt "$verify" ]
  [ "$verify" -lt "$push" ]
}

@test "the hand-back gate checks the published head, not the local commit list" {
  gate="$(section "$FIXUP" 'Hand-back gate (MUST)')"
  [ -n "$gate" ]
  printf '%s\n' "$gate" | grep -q 'origin/<default>..origin/<branch>'
  printf '%s\n' "$gate" | grep -qF "grep -E '^(fixup|squash|amend)!'"
  printf '%s\n' "$gate" | grep -qi 'published'
  # A local squash nobody pushed is still a PR full of fixups.
  printf '%s\n' "$gate" | grep -qi 'never the local commit list'
}

@test "the hand-back gate fails closed on an unreadable ref or range" {
  gate="$(section "$FIXUP" 'Hand-back gate (MUST)')"
  # A failed fetch/log must never read as "no offenders" — that would hand back.
  printf '%s\n' "$gate" | grep -q 'rev-parse --verify --quiet'
  printf '%s\n' "$gate" | grep -qi 'cannot verify'
  # Scoped to the checkout that holds the branch, like every other publish step.
  printf '%s\n' "$gate" | grep -q 'git -C "\$W"'
}

@test "the hand-back gate fetches explicit tracking refs and aborts on failure" {
  gate="$(section "$FIXUP" 'Hand-back gate (MUST)')"
  # Bare branch names fill FETCH_HEAD only: the tracking refs would stay stale.
  printf '%s\n' "$gate" | grep -qF '+refs/heads/<default>:refs/remotes/origin/<default>'
  printf '%s\n' "$gate" | grep -qF '+refs/heads/<branch>:refs/remotes/origin/<branch>'
  # A published squash is non-fast-forward, hence the forcing `+` on each ref.
  printf '%s\n' "$gate" | grep -q 'fetch failed — cannot verify'
}

@test "an offender is folded and published before the hand-back" {
  gate="$(section "$FIXUP" 'Hand-back gate (MUST)')"
  printf '%s\n' "$gate" | grep -qi 'Any offender'
  printf '%s\n' "$gate" | grep -qi 'publish the rewrite'
  printf '%s\n' "$gate" | grep -qi 'not ready'
  # An unattended run has no user to publish: it parks, it does not hand back.
  printf '%s\n' "$gate" | grep -qi 'parks'
}

@test "every pull-request hand-back sends the agent through the gate" {
  local file
  for file in "$SOFTWARE_DEV_FLAT" "$DEV_AGENT_FLAT" "$REVIEW_LOOP_FLAT" \
    "$TEAMLEAD_FLAT" "$AUTOBOT_FLAT" "$FULL_LOOP_FLAT" "$AUTO_DEV_FLAT" \
    "$WORKTREES_FLAT"; do
    grep -qi 'hand-back gate' "$file" \
      || { echo "no hand-back gate in $file"; false; }
  done
}

@test "opening a PR refuses a fixup-bearing head" {
  grep -qF 'carries no fixup!, squash! or amend! commit' "$CREATE_PR_FLAT"
  grep -qi 'hand-back of unfolded history' "$CREATE_PR_FLAT"
  grep -qi 'hand-back gate' "$CREATE_PR_FLAT"
}

@test "every force-push in the flow is a leased push" {
  # Catches `git push --force`, `git push -u origin --force` and `git -C <dir> push --force`.
  ! grep -qE '(^|[ `])push[^`]*[[:space:]]--force([^-]|$)' \
    "$FIXUP" "$COMMITS" "$WORKTREES" "$CREATE_PR" "$CREATE_PR_CMD"
}

@test "the squash approval says how the rewritten branch will be published" {
  workflow="$(section "$FIXUP" 'Workflow')"
  step5="$(printf '%s\n' "$workflow" | awk '/^### 5\./,/^### 6\./')"
  printf '%s\n' "$step5" | grep -qi 'git-force-push'
  printf '%s\n' "$step5" | grep -qi 'leased command'
}

@test "the lease is captured before the rewrite and never refreshed after" {
  workflow="$(section "$FIXUP" 'Workflow')"
  step5="$(printf '%s\n' "$workflow" | awk '/^### 5\./,/^### 6\./')"
  step7="$(printf '%s\n' "$workflow" | awk '/^### 7\./,/^### 8\./')"
  # Capture and base-fetch belong to the pre-rewrite step, not the hand-off step.
  printf '%s\n' "$step5" | grep -q 'rev-parse origin/<branch>'
  printf '%s\n' "$step5" | grep -q 'fetch origin <default>'
  printf '%s\n' "$step7" | grep -q 'force-with-lease=<branch>:<expected-sha>'
  ! printf '%s\n' "$step7" | grep -qE 'git (fetch|rev-parse)'
  ! printf '%s\n' "$workflow" | grep -qE 'git fetch origin <branch>'
}

@test "a stale checkout is reconciled before the lease is captured" {
  workflow="$(section "$FIXUP" 'Workflow')"
  step1="$(printf '%s\n' "$workflow" | awk '/^### 1\./,/^### 2\./')"
  printf '%s\n' "$step1" | grep -q 'rev-list --count HEAD..origin/<branch>'
  # A never-pushed branch has no such ref; the comparison must be guarded.
  printf '%s\n' "$step1" | grep -q 'rev-parse --verify --quiet origin/<branch>'
  grep -qi 'stop and reconcile' "$FIXUP_FLAT"
}

@test "an unpushed branch takes an ordinary push instead of a lease" {
  workflow="$(section "$FIXUP" 'Workflow')"
  step5="$(printf '%s\n' "$workflow" | awk '/^### 5\./,/^### 6\./')"
  step7="$(printf '%s\n' "$workflow" | awk '/^### 7\./,/^### 8\./')"
  printf '%s\n' "$step5" | grep -q 'rev-parse --verify --quiet origin/<branch>'
  printf '%s\n' "$step7" | grep -qi 'never been pushed'
  printf '%s\n' "$step7" | grep -q 'git push -u origin <branch>'
}

@test "the worktree finish squashes non-interactively, then publishes through the tool" {
  block="$(subsection "$WORKTREES" 'Squash fixups before merge')"
  printf '%s\n' "$block" | grep -q 'GIT_SEQUENCE_EDITOR=:'
  printf '%s\n' "$block" | grep -q 'origin/<default>'
  # The publish goes through the gated tool, leased to the captured head.
  printf '%s\n' "$block" | grep -q 'devbot tool git-force-push'
  printf '%s\n' "$block" | grep -q -- '--expect "$expected_sha"'
  # Refresh, then capture the lease, then rebase — in that order.
  fetch="$(line_no "$block" 'git -C <worktree> fetch --all --prune')"
  lease="$(line_no "$block" 'expected_sha=')"
  rebase="$(line_no "$block" 'rebase -i --autosquash')"
  [ -n "$fetch" ] && [ -n "$lease" ] && [ -n "$rebase" ]
  [ "$fetch" -lt "$lease" ]
  [ "$lease" -lt "$rebase" ]
  # A checkout behind, or a force-reset/deleted ref, must reconcile first.
  printf '%s\n' "$block" | grep -q 'before="$(git -C <worktree> rev-parse origin/<branch>)"'
  printf '%s\n' "$block" | grep -q 'rev-list --count HEAD..origin/<branch>'
  printf '%s\n' "$block" | grep -q 'reconcile before squashing'
  # The lease is only meaningful if the branch ref was not refreshed after capture.
  ! printf '%s\n' "$block" | grep -qE 'git -C [^ ]+ fetch origin <branch>'
}

@test "the target is proved unique with an all-refs containment check" {
  grep -q 'for-each-ref --contains' "$FIXUP_FLAT"
  grep -q 'grep -vxF' "$FIXUP_FLAT"
  grep -qi 'anything left is a sibling' "$FIXUP_FLAT"
}

@test "every remote is refreshed before the containment classification" {
  workflow="$(section "$FIXUP" 'Workflow')"
  step1="$(printf '%s\n' "$workflow" | awk '/^### 1\./,/^### 2\./')"
  fetch="$(line_no "$step1" 'git fetch --all --prune')"
  check="$(line_no "$step1" 'for-each-ref --contains')"
  [ -n "$fetch" ] && [ -n "$check" ]
  [ "$fetch" -lt "$check" ]
  # A fetch can hide a deletion or a force-reset; the head is compared around it
  # and a mismatch stops the workflow before any lease is captured.
  printf '%s\n' "$step1" | grep -q 'before="$(git rev-parse origin/<branch>)"'
  printf '%s\n' "$step1" | grep -q 'stop and reconcile'
  printf '%s\n' "$step1" | grep -q 'exit 1'
}

@test "the vault scan walks commit path history, not the net diff" {
  grep -q 'git log --format= --name-only' "$TAG_FLAT"
  grep -q -- '--merges' "$TAG_FLAT"
  grep -q 'origin/<default>..<source-branch>' "$TAG_FLAT"
  grep -qF '"${base}..${source}"' "$MODULE_DIR/tools/git.sh"
}

@test "a pushed feature branch is not classified as shared" {
  export GIT_CONFIG_GLOBAL="$BATS_TEST_TMPDIR/gitconfig"
  export GIT_CONFIG_NOSYSTEM=1
  git config --global user.email test@example.com
  git config --global user.name Test
  git config --global commit.gpgsign false
  git init -q --bare "$BATS_TEST_TMPDIR/origin.git"
  git clone -q "$BATS_TEST_TMPDIR/origin.git" "$BATS_TEST_TMPDIR/work"
  cd "$BATS_TEST_TMPDIR/work" || return 1
  echo a > a.txt
  git add a.txt
  git commit -qm "chore: initial"
  git push -q -u origin HEAD:main
  git checkout -q -b 'feature/foo+bar'
  echo b > b.txt
  git add b.txt
  git commit -qm "feat: b"
  git push -q -u origin 'feature/foo+bar'

  sha="$(git rev-parse HEAD)"
  current="$(git branch --show-current)"
  # The documented check: the branch and its own remote-tracking ref are expected.
  others="$(git for-each-ref --contains="$sha" --format='%(refname)' refs/heads refs/remotes \
    | grep -vxF -e "refs/heads/${current}" -e "refs/remotes/origin/${current}" || true)"
  [ -z "$others" ]
}

@test "the PR stage checks the range for memory-vault files, path-scoped" {
  stage="$(section "$FIXUP" 'PR stage')"
  printf '%s\n' "$stage" | grep -q -- '--name-only'
  printf '%s\n' "$stage" | grep -q '<devbot_dir>/memory'
  printf '%s\n' "$stage" | grep -qi 'confirm the human wants that'
}

@test "the release recipe re-checks immediately before merging" {
  # Once before publishing, once after the human publishes the rewrite.
  [ "$(grep -c 'check_release_guards || exit 1' "$TAG")" -eq 2 ]
  # The rewrite must be published before `gh pr merge`, which reads the remote,
  # and only from a checkout that already matches the remote head.
  grep -qF 'force-with-lease=<source-branch>:$expected' "$TAG"
  grep -q 'does not match origin — reconcile before rewriting' "$TAG"
}

@test "the containment check treats no sibling as the normal case" {
  grep -q 'siblings="$(git for-each-ref --contains' "$FIXUP_FLAT"
  grep -q 'target is shared' "$FIXUP_FLAT"
}

@test "the release recipe keeps the protected path off the local merge" {
  grep -qi 'the PR merge replaces the local merge' "$TAG_FLAT"
  grep -qi 'do not run `devbot tool tag merge`' "$TAG_FLAT"
}

@test "the release merge path guards against publishing vault commits" {
  grep -qi 'memory-vault commits would be published' "$TAG_FLAT"
  grep -q -- '--name-only' "$TAG_FLAT"
  # Fail closed when the base is unresolvable — an empty range proves nothing.
  grep -qi 'cannot verify vault commits' "$TAG_FLAT"
  # A trailing separator in the setting must not become `<dir>//memory/`.
  grep -qF 'while [ "${vault%/}" != "$vault" ]' "$TAG_FLAT"
}

@test "every squash base is origin/<default>, never the local default" {
  stage="$(section "$FIXUP" 'PR stage')"
  printf '%s\n' "$stage" | grep -q 'origin/<default>'
  printf '%s\n' "$stage" | grep -qi 'never the local'
  bases="$(section "$FIXUP" 'Choosing the rebase base')"
  printf '%s\n' "$bases" | grep -q 'origin/<default>'
  # A rebase onto the bare local default would carry stranded memory commits into the PR.
  ! printf '%s\n' "$bases" | grep -qE 'autosquash (main|master|<default>)( |$)'
}

@test "the publish goes through the gated tool, with the human as the fallback" {
  workflow="$(section "$FIXUP" 'Workflow')"
  step7="$(printf '%s\n' "$workflow" | awk '/^### 7\./,/^### 8\./')"
  # The tool is the agent's only route; the shell guard stays absolute.
  printf '%s\n' "$step7" | grep -q 'git-force-push'
  printf '%s\n' "$step7" | grep -qi 'never types one into a shell'
  printf '%s\n' "$step7" | grep -qi 'human'
  grep -qi 'guards module blocks' "$SOFTWARE_DEV_FLAT"
}

@test "the release PR merge path refuses to rebase-merge outstanding fixups" {
  grep -qi 'fold the fixups before merging' "$TAG_FLAT"
  # --oneline prefixes the SHA, so an anchored subject match must use --format=%s.
  grep -q 'git log --format=%s' "$TAG_FLAT"
  grep -qi 'rebase' "$TAG_FLAT"
  grep -qi 'squash' "$TAG_FLAT"
}

@test "the commit protocol keeps the pre-merge publish gated" {
  grep -qi 'never push' "$SOFTWARE_DEV_FLAT"
  grep -qi 'guards module blocks' "$SOFTWARE_DEV_FLAT"
  grep -qi 'pre-merge squash' "$SOFTWARE_DEV_FLAT"
  grep -qi 'pre-merge squash' "$DEV_AGENT"
  grep -qi 'force-with-lease' "$DEV_AGENT"
  # The tool is the only route; the switch decides whether the agent may take it.
  grep -qi 'git-force-push' "$SOFTWARE_DEV_FLAT"
  grep -qi 'allow_force_push' "$DEV_AGENT"
}

@test "git-atomic-commits routes a correction on this branch to a fixup" {
  grep -qi 'fixup' "$ATOMIC_FLAT"
  grep -qi 'default branch' "$ATOMIC_FLAT"
  grep -qi 'devbot:git-fixup-commits' "$ATOMIC_FLAT"
}

@test "the commit command uses the unique-to-this-branch criterion" {
  grep -qi 'unique to the current branch' "$COMMIT_CMD"
  ! grep -qi 'not yet in another branch' "$COMMIT_CMD"
}

@test "opening a PR forbids the push and points at the human-run squash" {
  grep -qi 'guards module blocks' "$CREATE_PR_FLAT"
  grep -qi 'force-push' "$CREATE_PR_CMD"
  grep -qi 'human' "$CREATE_PR_CMD"
}

@test "the worktree finish reports the pull request by its URL" {
  local finish
  finish="$(section "$WORKTREES" 'Finish' | tr '\n' ' ' | tr -s ' ')"
  [ -n "$finish" ]
  printf '%s\n' "$finish" | grep -qF 'and report its URL'
  # The bare forms are banned: a number, `#<n>`, and "the PR".
  ! printf '%s\n' "$finish" | grep -qE '(PR|pull request) ?#[0-9]+'
}

@test "the squash publish names the pull request by its URL" {
  local step
  step="$(subsection "$FIXUP" '7. Publish the squash' | tr '\n' ' ' | tr -s ' ')"
  [ -n "$step" ]
  printf '%s\n' "$step" | grep -qF "the pull request's URL"
  ! printf '%s\n' "$step" | grep -qF "the PR's"
}

@test "advanced operations points at the sanctioned pre-merge squash" {
  grep -qi 'exception' "$ADVANCED_FLAT"
  grep -qi 'devbot:git-fixup-commits' "$ADVANCED_FLAT"
}

@test "memory vault commits are ordinary commits, never fixups" {
  grep -qi 'ordinary commits' "$COMMIT_MEMORIES_FLAT"
  grep -qi 'never fixups' "$COMMIT_MEMORIES_FLAT"
  ! grep -qi 'git commit --fixup' "$COMMIT_MEMORIES_FLAT"
  grep -qi 'never fixups and never on the default branch' "$MEMORY_MGMT_FLAT"
}

@test "the commit policy sends memory to commit-memories, not the main checkout" {
  grep -qi 'commit-memories' "$COMMITS_FLAT"
  grep -qi 'temporary linked worktree and memory branch' "$COMMITS_FLAT"
  # The retired exception is what this change removes; it must not come back.
  ! grep -qi 'except the finish flow' "$COMMITS_FLAT"
}

@test "memory notes are published on their own branch, not left on the local default" {
  grep -qi 'published through a pull request' "$REMEMBER_FLAT"
  grep -qi 'never committed to the local default branch' "$REMEMBER_FLAT"
  grep -qi "opens or appends each group's standing pull request" "$REMEMBER_FLAT"
  grep -qi 'Report every pull request URL' "$COMMIT_MEMORIES_FLAT"
}

@test "memory publishing never switches the main checkout's branch" {
  grep -qi 'never switch its checked-out branch' "$COMMIT_MEMORIES_FLAT"
  grep -qi 'temporary linked worktree' "$COMMIT_MEMORIES_FLAT"
  grep -qi 'branch is never switched' "$WORKTREES_FLAT"
}

@test "the worktree policy keeps memory off the task PR and gives it its own" {
  grep -qi 'carries only its work commits' "$WORKTREES_FLAT"
  grep -qi 'Never put vault commits on a task branch' "$WORKTREES_FLAT"
  grep -qi 'stranded local commit' "$WORKTREES_FLAT"
  grep -qi 'let the user decide' "$WORKTREES_FLAT"
}

@test "the fixup rule names a memory-vault commit as an ordinary commit" {
  grep -qi 'memory-vault commit' "$FIXUP_FLAT"
  grep -qi 'ordinary commit' "$FIXUP_FLAT"
  grep -qi 'commit-memories' "$FIXUP_FLAT"
}

@test "no publish path keys the lease on a qualified ref" {
  block="$(subsection "$WORKTREES" 'Squash fixups before merge')"
  step7="$(section "$FIXUP" 'Workflow')"
  # A fully-qualified key can leave the push unforced (non-fast-forward).
  ! printf '%s\n' "$block" | grep -q 'force-with-lease=refs/heads/'
  ! printf '%s\n' "$step7" | grep -q 'force-with-lease=refs/heads/'
  # The tool receives the captured head, which it keys on the short branch name.
  printf '%s\n' "$block" | grep -q -- '--expect "$expected_sha"'
  grep -qF 'force-with-lease=<branch>:<expected-sha>' "$FIXUP"
}
