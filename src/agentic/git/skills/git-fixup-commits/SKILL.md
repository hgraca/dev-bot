---
name: devbot:git-fixup-commits
description: "Use when correcting a commit unique to the branch. Triggers on 'fixup', 'squash this into', 'autosquash', 'amend an earlier commit'."
---

# Fixup Commits

When a change corrects a commit that is unique to the current branch, record it as a fixup against that commit instead of adding a loose "fix typo" commit. The eventual history stays atomic, and the rewrite stays a separate, explicitly approved step.

The core distinction: **creating a fixup commit is always safe** — it only adds a commit. **Squashing it rewrites history** — it does not.

## Branch scope (MUST)

The deciding question is whether the **target commit is unique to this branch** — not whether it has
been pushed. A target is unique when it is reachable from neither the default branch nor any other
branch.

- **Target commit is unique to this branch** (a feature branch, including one with an open pull request) — the correction MUST be recorded as a fixup against that commit. This is the default workflow, not an option, and it applies to pushed commits too: creating a fixup only _adds_ a commit, so it is safe at any point in the branch's life. Only the later squash rewrites anything.
- **Target commit is reachable from the default branch** (`main`, `master`, …), or from another branch — never record a fixup. That history is shared; a correction there is a normal follow-up commit.
- **Before merging** — fixup commits MUST be squashed into their targets first; they must never reach the default branch. Projects commonly enforce this with a CI check that fails a PR whose branch still contains fixup!/squash!/amend! commits, so an unsquashed fixup is expected to fail that check until it is folded in. See [PR stage](#pr-stage).

## Choose the right action first

| Situation                                                        | Action                                                                  |
| ---------------------------------------------------------------- | ----------------------------------------------------------------------- |
| Correction to a commit unique to this branch (pushed or not)     | `git commit --fixup=<sha>`                                              |
| The target commit is itself a fixup                              | Target the commit it fixes — never create fixup! fixup!                 |
| Correction to a commit already reachable from the default branch | Normal follow-up commit — fixups are forbidden there                    |
| Branch under review with per-commit comments                     | The fixup is still right; ask before _squashing_, not before committing |
| Memory/global note lives in another repository                   | Commit in the repository that owns the note; a fixup has no target here |

## Workflow

### 1. Identify the target commit

```bash
# Remember the remote head before refreshing: a fetch hides a deletion or a
# force-reset to an ancestor.
before=""
git rev-parse --verify --quiet origin/<branch> >/dev/null && before="$(git rev-parse origin/<branch>)"
git fetch --all --prune                     # every remote the containment check reads
after="$(git rev-parse --verify --quiet origin/<branch> 2>/dev/null || true)"
if [[ "${before}" != "${after}" ]]; then
  echo "origin/<branch> changed (${before:-absent} -> ${after:-absent}) — stop and reconcile"
  exit 1
fi
git log --oneline origin/<default>..HEAD     # commits unique to this branch — the safe candidates
current="$(git branch --show-current)"       # this branch and its own origin/<current> are expected
siblings="$(git for-each-ref --contains=<target-sha> --format='%(refname)' refs/heads refs/remotes \
  | grep -vxF -e "refs/heads/${current}" -e "refs/remotes/origin/${current}" || true)"
[[ -z "${siblings}" ]] || { echo "target is shared: ${siblings}"; exit 1; }
if git rev-parse --verify --quiet origin/<branch> >/dev/null; then
  git rev-list --count HEAD..origin/<branch>   # > 0: you are behind
fi
git log --oneline -10
git blame -L <start>,<end> -- path/to/file   # which commit introduced these lines
git log -S '<changed string>' --oneline      # commits that added/removed a string
git log --oneline -G '<regex>'               # commits whose diff matches a pattern
```

Target the commit that _introduced_ the thing being corrected, not merely a later commit that touched the same file. `git blame` on the pre-correction version of the line is the most reliable signal. Confirm with `git show --stat <target-sha>`.

The range is a filter, not proof: a commit can be in `origin/<default>..HEAD` and still be reachable from a sibling branch (`release`, another worktree's branch). Fetch **every** remote first (`--all`) — containment reads all `refs/remotes`, so refreshing only `origin` leaves a sibling on another remote stale, and the target looks unique. The containment check then proves uniqueness: it lists every ref holding the target, so exclude the current branch and its own remote-tracking ref by exact ref name (fixed-string matching, so a branch called `feature/foo+bar` is not misread as a regex). Anything left is a sibling: stop. Capture the filtered result rather than piping it straight into the shell — no sibling is the normal case, and `grep`'s exit 1 there must not abort a `set -e` workflow.

A remote head that changed during the fetch stops the workflow: a branch that moved on (or was rewritten), a ref that vanished, or one that appeared — each means your checkout no longer matches the PR, and a lease captured afterwards would make the rewrite overwrite it. Stop and reconcile before creating a fixup. The `HEAD..origin/<branch>` count alone cannot see a force-reset to an ancestor or a deleted ref, which is why the head is captured before the fetch and compared after.

If the correction spans lines from two different commits, split it and fix up each part separately. A fixup belonging to two commits belongs to neither.

### 2. Stage only the corrective changes

```bash
git add -p path/to/file      # or: git add <specific paths>
git diff --cached            # verify the staged diff is ONLY the correction
```

Nothing else may ride along. Anything extra gets silently rewritten into an old commit, which is much harder to notice later than a bad standalone commit.

### 3. Create the fixup commit

```bash
git commit --fixup=<target-sha>
# whole files only — no -m: git writes the fixup! message
devbot tool git-commit --fixup <target-sha> <paths…>
```

The tool stages whole files (`git add -u -- <paths>`), so it widens a partial stage from step 2 —
keep `git add -p` + `git commit --fixup=<target-sha>` when only part of a file is the correction.

This writes a commit titled `fixup! <target subject>` — the marker `--autosquash` looks for later.

### 4. Do not autosquash automatically

Stop here unless the user asked for history cleanup. The fixup commit is a valid, informative state: it records "this belongs to that commit" without destroying anything. Report what was created and leave the squash decision to the user.

### 5. Capture the lease, then show the plan and ask for approval

Capture the expected remote head **before** any rewrite. Step 1 refreshed every origin ref; from here on,
refresh only the base — fetching `<branch>` would adopt a colleague's newer tip as the lease:

```bash
# Only a published branch has a remote head to lease.
git rev-parse --verify --quiet origin/<branch> >/dev/null \
  && git rev-parse origin/<branch>     # expected head — save it; the publish needs it
git fetch origin <default>        # refresh the base only, never <branch>

git log --oneline origin/<default>..HEAD    # the commits to be rewritten

# Print the exact autosquash plan without executing it.
# The editor prints the todo list then fails, so the rebase aborts untouched.
GIT_SEQUENCE_EDITOR='grep -v "^#" "$1"; false' \
  git rebase -i --autosquash origin/<default>
```

That prints the `pick`/`fixup` lines showing precisely which commit folds into which, exits non-zero, and leaves history unchanged. There is no `git rebase --dry-run`; this is the substitute. (Using bare `cat` here hangs — it reads stdin — so keep the `"$1"`.)

State the base, how many commits are affected, which fixups fold into which targets, and whether any of them have been pushed. When the branch is published, say how the push will be published — the `git-force-push` tool when the project allows it, otherwise the exact leased command from step 7. Then wait for a yes.

That yes covers the squash. The publish follows step 7: the tool when `workspace.allow_force_push` is on, the human's command otherwise.

### 6. Apply the squash

Capture the identity first — it must survive the fold, and step 5's fetch may have moved the base
underneath you:

```bash
base="$(git rev-parse origin/<default>)"
tree_before="$(git rev-parse HEAD^{tree})"
delta() { git diff origin/<default>...HEAD | git patch-id --stable; }
before="$(delta)"
GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash origin/<default>
```

`GIT_SEQUENCE_EDITOR=:` replaces the todo-list editor with a no-op (`:` is a shell builtin that succeeds silently), accepting the pre-arranged list without opening an editor. This is safe _only because_ the plan was reviewed in step 5 — never combine it with an unreviewed rebase.

**Verify the delta immediately (MUST)** — which comparison is exact depends on whether the base moved:

```bash
if [ "$(git rev-parse origin/<default>)" = "${base}" ]; then
  [ "$(git rev-parse HEAD^{tree})" = "${tree_before}" ]   # base unmoved: exact
else
  [ "$(delta)" = "${before}" ]                            # base moved: patch identity
fi
```

A bare `a && b` here is wrong: when the base moved the first test fails, the second never runs, and a
correct squash reads as broken. Base unchanged, the tree must be byte-identical — that is the exact
check, and the only one that sees a whitespace-only fixup vanish. Base moved (a fetch landed ahead of
the rebase), the tree legitimately carries the new base, so compare patch identity instead. `git
patch-id` ignores hunk line numbers and whitespace, so it survives the move; it is deliberately the
fallback, and it is blind to a whitespace-only change, so a mismatch there is read with `git range-diff
<pre-squash-sha>...HEAD` before acting. Never hash the raw diff: its hunk headers move with the base
and would call a correct squash broken. A rebase finished with `git rebase --continue` can silently
skip a fixup while reporting "Successfully rebased" — the exit message is not evidence. A dropped
fixup is undone with `git reset --hard ORIG_HEAD` and the squash redone; context the base rewrote
around your hunks is not a lost fold.

### 7. Publish the squash

The push is a force-push, and the agent never types one into a shell — the guards deny the force-push
forms they know, `--force-with-lease` and `+<refspec>` among them, on every shell channel, and
continue to. There are two ways to publish, and the project's switch picks the first one:

```bash
devbot tool project-for-path <file> --key allow-force-push    # true → the tool, false → the human
```

- **The project sets `workspace.allow_force_push: true`** — run the `git-force-push` tool of the
  `git` module (MCP: `git-force-push`; CLI: `devbot tool git-force-push`), passing the sha captured
  in step 5 as the lease. The lease is required: the tool refuses to push without it, because a
  lease compared against the local remote-tracking ref is a plain `--force` once anyone has fetched
  the branch.

  ```bash
  # The tool refuses the default branch and needs the config switch; it never runs a bare --force.
  devbot tool git-force-push --cwd <worktree> --branch <branch> --expect <expected-sha>
  ```

- **Otherwise** — hand the human the command, as the publish is their decision:

  ```bash
  git push --force-with-lease=<branch>:<expected-sha> origin <new-head>:<branch>
  ```

Either form leases the push: `--force-with-lease=<branch>:<expected-sha>` refuses it unless the remote
branch still points at `<expected-sha>`. The key must be the **short** branch name, identical to the
refspec destination: a fully-qualified `refs/heads/<branch>` key can end up not associated with the
pushed ref, and git then runs the push unforced — reported as a plain `non-fast-forward` rejection.
The bare form compares against the local remote-tracking ref instead, so fetching `<branch>` first
would adopt a colleague's new tip as the expected value and overwrite it silently — never fetch
`<branch>` between capturing the sha and the push, and never use bare `--force`. Tell the
human the new head and the pull request's URL; its checks re-run when it lands.

A branch that has never been pushed has no `origin/<branch>` and no lease to capture: publishing it
after the squash needs no force at all — the `worktree` tool's `push` does it with `-u`, or the human
runs an ordinary `git push -u origin <branch>`.

### 8. Never rewrite shared history outside this flow

Creating a fixup is not rewriting, so it never needs approval. Squashing a branch that is yours
alone — including its open pull request — is the flow above. Everything else is the check in
`devbot:git-commits` under **Rewriting history (MUST)**: run it before proposing anything in step 5,
and state plainly whether any target has been pushed.

## PR stage

While a pull request is open, the branch keeps its history: every correction to the branch's own
commits is a fixup, never a new `fix(...)` commit. The reviewer reads the branch as it evolves, and
the squash is what makes the final history atomic.

Just before merge:

1. **Capture and fetch** — `git rev-parse origin/<branch>` records the lease, then `git fetch origin <default>` refreshes the base. Never fetch `<branch>` itself: that would move the lease onto a colleague's tip.
2. **Squash** — `GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash origin/<default>`, after showing the plan and getting approval (steps 5–6). Base on **`origin/<default>`, never the local `<default>`**: the local default may carry stranded commits, and rebasing onto it would make them ancestors of the branch and publish them with the rewrite.
3. **Confirm** — nothing folded short of its target, the tree or patch identity is unchanged, and any vault files in the range are listed:

   ```bash
   git log --oneline origin/<default>..HEAD                                     # no fixup!/squash!/amend! subjects
   git rev-parse HEAD^{tree}                                                    # base unmoved: pre-squash tree
   git diff origin/<default>...HEAD | git patch-id --stable                     # base moved: pre-squash id
   git log -m --format= --name-only origin/<default>..HEAD -- <vault-path>      # vault files: decide with the human
   ```

   `<vault-path>` is `<devbot_dir>/memory` — or plain `memory/` when `<devbot_dir>` is `.`. Vault commits are ordinary commits, so the subject check cannot see them. Anything listed publishes with the branch — confirm the human wants that before merging.

4. **Publish** — through the `git-force-push` tool when the project sets `workspace.allow_force_push`, otherwise hand `git push --force-with-lease=<branch>:<expected-sha> origin <new-head>:<branch>` to the human (step 7).

Do not merge the pull request while fixup subjects are still on the branch.

## Hand-back gate (MUST)

**No agent hands back a pull request — presents it to the user as ready to merge — while its
published head carries a fixup!, squash! or amend! commit.** The hand-back is the workflow's final
step, a task or assignment report, a team lead's relay, an autonomous run's finish. A finish-flow
publisher that only reports a pull request's URL as data is not a hand-back. The squash above is how
the branch gets clean; this gate is what proves it happened.

Check the **published** head, never the local commit list: a local squash nobody pushed is still a
pull request full of fixups. Run it in the checkout that holds the branch, and fail closed — an
unreadable ref or range means "cannot verify", never "clean".

```bash
W="<the checkout holding the branch>"
# Name the destinations: fetching bare branch names fills FETCH_HEAD only, and a
# published squash is non-fast-forward, so each tracking ref needs the `+`.
# After the publish, the lease is already spent; a failed fetch must not look clean.
git -C "$W" fetch origin \
  "+refs/heads/<default>:refs/remotes/origin/<default>" \
  "+refs/heads/<branch>:refs/remotes/origin/<branch>" \
  || { echo "hand-back gate: fetch failed — cannot verify" >&2; exit 1; }
for ref in "origin/<default>" "origin/<branch>"; do
  git -C "$W" rev-parse --verify --quiet "$ref" >/dev/null \
    || { echo "hand-back gate: $ref is unreadable — cannot verify" >&2; exit 1; }
done
subjects="$(git -C "$W" log --format='%s' "origin/<default>..origin/<branch>")" \
  || { echo "hand-back gate: the range cannot be read — cannot verify" >&2; exit 1; }
offenders="$(printf '%s\n' "${subjects}" | grep -E '^(fixup|squash|amend)!' || true)"
[ -z "${offenders}" ] || { printf '%s\n' "${offenders}"; exit 1; }
```

- **No offenders** — hand back.
- **Any offender** — fold them with the [PR stage](#pr-stage) squash, verify it, publish the rewrite,
  then run this check again. The hand-back waits for the publish, not the other way round.
- **The publish is the human's** (`workspace.allow_force_push` off) — the pull request is not ready.
  Report it as awaiting the squash publish, give the exact `git push --force-with-lease` command from
  step 7, and never present it as the hand-back; verify the new head after it lands. An unattended
  run (AutoBot, a cron tick) parks at that state and names the command — it does not report the pull
  request ready.

A required CI guard is a backstop, not this gate: it fails a pull request the agent would otherwise
hand back, so a green hand-back must already satisfy it. In a project without one, this check is the
only thing between the user and a PR whose history still says fixup!.

## Verify the result

```bash
git log --oneline <base>..HEAD    # no fixup! subjects should remain
git rev-parse HEAD^{tree}         # base unmoved: must equal the pre-squash tree
git diff <base>...HEAD | git patch-id --stable   # base moved: must equal the pre-squash id
```

This runs after **every** squash, not as a final courtesy — step 6 states the MUST and how to read
each result. The tree is exact and catches every content change, a whitespace-only fixup included, but
only while `<base>` stays where it was; `git patch-id` survives a base that moved and is blind to
whitespace. A raw `git hash-object` of the diff is neither: its hunk headers move with the base. With
`--root` the base commit is itself rewritten, so capture the identity against a ref the rewrite does
not touch.

## Choosing the marker

| Command                           | Resulting commit               | On autosquash                                 |
| --------------------------------- | ------------------------------ | --------------------------------------------- |
| `git commit --fixup=<sha>`        | `fixup! <subject>`             | Folds in, target's message kept               |
| `git commit --squash=<sha>`       | `squash! <subject>`            | Folds in, both messages offered for editing   |
| `git commit --fixup=amend:<sha>`  | `amend! <subject>`             | Folds in content **and** replaces the message |
| `git commit --fixup=reword:<sha>` | `amend! <subject>`, empty tree | Replaces the message only, no content change  |

Default to `--fixup`. Reach for `amend:` or `reword:` when the original message was wrong or the change makes it inaccurate. `reword:` needs a clean index since it carries no content.

**Important for `amend:` and `reword:`** — git opens an editor prefilled with two lines:

```
amend! feat: add thing        <- the marker; leave this line alone
feat: add thing               <- the replacement message; edit this
```

Edit the second line and below. Deleting or altering the first line destroys the marker, and autosquash will silently leave the commit standing as an ordinary commit instead of folding it in.

Multiple fixups may target the same commit; autosquash applies them in commit order.

## Choosing the rebase base

The base must be an ancestor of the oldest commit being modified, and as recent as possible to limit the blast radius:

```bash
git rebase -i --autosquash origin/<default>  # everything unique to the branch — usually right
git rebase -i --autosquash <target-sha>^     # tightest base when fixing one commit
git rebase -i --autosquash --root            # entire history — rarely wanted
```

Prefer `origin/<default>` over the local `<default>`: the local branch may carry unpushed commits, and using it as the base pulls them into the rewrite.

`<target-sha>^` fails on a root commit, where `--root` is needed. Add `--autostash` if the user has uncommitted work to preserve across the rebase.

## Autosquash matching

`--autosquash` reorders the todo list so each fixup!/squash!/amend! commit sits directly after its target, marked to fold in. It matches on the commit _subject line_, or on the sha recorded when `--fixup=<sha>` was used. Two consequences:

- If a target's subject is later reworded, subject-based matching breaks and the fixup stays a standalone commit. Always check `git log --oneline` after a rebase.
- `rebase.autosquash=true` in the user's config makes this the default for every interactive rebase. Check with `git config --get rebase.autosquash` — if set, a plain `git rebase -i` also folds fixups, which may surprise the user.

## When the rebase goes wrong

```bash
git rebase --abort        # bail out, return to pre-rebase state
git rebase --continue     # after resolving conflicts
```

If a rebase completed and the result is wrong, the old history is still reachable:

```bash
git reset --hard ORIG_HEAD    # quickest recovery right after a bad rebase
git reflog                    # find the pre-rebase HEAD, e.g. HEAD@{5}
git reset --hard HEAD@{5}
```

Conflicts during an autosquash rebase usually mean the fixup was aimed at the wrong target, or a later commit already touched those lines. Abort, re-check with `git blame`, and retarget rather than resolving through it.

## When not to use fixup

- **The commit is already reachable from the default branch or another branch** → normal follow-up commit
- **A memory-vault commit** → an ordinary commit containing only the memory files, on the memory pull request's branch (`devbot:commit-memories`); never a fixup on a task branch
- **The change is not a correction to code this branch introduced, but new independent behaviour** → a new atomic commit, not a fixup
- **The target is the most recent commit with nothing stacked on it** → `git commit --amend` is simpler
- **The branch is under review with per-commit comments** → the fixup is still right; ask before squashing
