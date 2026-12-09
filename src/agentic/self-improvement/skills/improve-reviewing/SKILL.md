---
name: devbot:improve-reviewing
description: "Use at wrap-up when the session ran a review loop whose reviewer is not our own. Triggers on 'make the reviewer catch what this review caught', 'improve the reviewer'."
---

# Skill: Improve Reviewing from External Feedback

A review loop on the session's pull request — Copilot's, a human's, another tool's — is the only
evidence we get of what our reviewer still cannot see. This skill turns that evidence into a pull
request against the dev-bot repository that makes the reviewer catch those issues before a pull
request exists.

The loop must be **external**: the pull request's own loop with a reviewer that is not us. Our own
`@reviewer` pass before the pull request exists is not one — it leaves no `@reviewer`-independent
finding to learn from — and with no external loop a speculative rule makes the reviewer worse, not
better.

## When to Apply

- The finish flow (see `devbot:agent-communication`), after `devbot:reconcile-work`, when the
  session ran an external review loop.
- The user asks to make the reviewer catch what an external review caught.

## Where a gap lands

Each rule has one owner:

| Gap                                                                    | Owner                                               |
| ---------------------------------------------------------------------- | --------------------------------------------------- |
| what the reviewer **inspects and flags** — steps, checks, report       | `src/agentic/devteam/skills/review-implementation/` |
| reviewer **behaviour** — how it works or reports, its skill references | `src/agentic/devteam/agents/reviewer.md`            |
| how a review **loop** runs                                             | `review-loop`, `gh-review-loop` or `gh-create-pr`   |

Inside the first owner the two halves are separate: the procedure — the numbered steps, the check
index and the report template — lives in `SKILL.md`, and the checks themselves live in
`references/<surface>.md`, opened by the trigger the diff meets.

Paths are relative to the dev-bot repository root. A gap belonging to any other skill or agent is
raised as a follow-up, not landed here. No change touches production code or a file with `no-vcs` in
its name.

Write it as a check, never as one project's incident: no project, product, customer or
consumer-repository name appears in the change or in the pull-request body. A rule shaped around one
codebase misleads the reviewer in the next one.

## Procedure

### 1. Locate the dev-bot repository

The target is the installed toolkit's own checkout, not the project the session worked in:

```bash
root="$DEV_BOT_ROOT"
git -C "$root" remote get-url origin        # the repository the pull request targets
```

When `DEV_BOT_ROOT` is empty, resolve this skill's directory **physically** before walking up: the
path the harness reports is a farm link, so `pwd -P` is what leads into the dev-bot checkout.

```bash
dir="$(cd "<this skill's base directory>" && pwd -P)"
while [ "$dir" != "/" ] && [ ! -d "$dir/src/agentic" ]; do dir="$(dirname "$dir")"; done
root="$dir"
```

If neither route yields a directory holding `src/agentic/`, stop and ask the user where the dev-bot
checkout is — never guess, and never work in the current project instead. When `gh` cannot push to or
open a pull request against that repository, stop and report it.

### 2. Collect the findings

Read them from the session before it is gone — the whole review conversation on the pull request(s)
it worked, not only its inline threads. A body-only finding leaves no thread, and the wrap-up squash
folds each fixup! commit into its target, so the commits no longer name the gap either. Collect
from the review bodies and top-level comments (`gh pr view <pr> --json reviews,comments`), the inline
threads (`gh api repos/<owner>/<repo>/pulls/<pr>/comments`), and the fixup! commits still present,
which `devbot:review-loop` writes one per finding.

For each finding capture what was flagged, its category (correctness, security, performance,
architecture, testing, style), whether it took a code change, and whether our reviewer should have
caught it. Keep only the findings our reviewer should have caught and does not already cover — check
that second part against every target file the table names, never from memory.

### 3. Pick the branch

Gaps recur across sessions by definition, so never assume a fresh start: reuse the branch that
already exists, and cut a new one only when there is none. Everything below runs **from `$root`**,
because `worktree.sh` resolves the repository from the working directory and the wrap-up normally
runs in the consumer project:

```bash
cd "$root"
# The standing pull request this skill appends to, on whatever branch it sits.
gh pr list --state open --limit 200 --json number,url,headRefName,title \
  --jq '.[] | select(.title == "chore(improve-reviews): improve review skill")'
# Every state of a run's own pull request — a merged one is not a new one.
gh pr list --head chore/<slug> --state all --json number,url,state
```

An empty standing answer means "none", not that the query was wrong. The limit is deliberate —
`gh pr list` pages at 30, and a standing pull request beyond that page would read as none and invite a
twin. Match the title exactly in `--jq`, never through `--search`. When the lookup prints more than one, do
not guess and do not open a third: list them, name the collision in the report, and stop — no branch
is selected and nothing is published, because the finish flow does not wait for that answer.

The state then decides the branch:

- **The standing pull request** — its `<headRefName>`; this session opens no pull request of its own.
- **An open one on the slug** — that branch; `create` refuses a branch that already exists.
- **A merged or closed one** — closed work, never revived: take a new slug.
- **A branch with no pull request** — a declined run: continue it, or take a new slug when
  abandoned.

Branch, worktree and push mechanics are `devbot:git-worktrees`. Resolve the path, never rebuild it:
take the state first, and only the state that applies is acted on.

```bash
wt="$root/src/agentic/git/tools/worktree.sh"
dir="$(devbot tool project-for-path "$root" --key devbot_dir)"
if worktree="$(bash "$wt" path chore/<slug> 2>/dev/null)"; then
  :                                              # registered: reuse it as it is
elif git -C "$root" rev-parse --verify --quiet refs/heads/chore/<slug> >/dev/null; then
  git -C "$root" worktree add "$dir/worktrees/chore-<slug>" chore/<slug>
  worktree="$dir/worktrees/chore-<slug>"         # local, ahead or not: never re-fetched
elif git -C "$root" ls-remote --exit-code --heads origin chore/<slug> >/dev/null 2>&1; then
  git -C "$root" fetch origin chore/<slug>:chore/<slug>
  git -C "$root" worktree add "$dir/worktrees/chore-<slug>" chore/<slug>
  worktree="$dir/worktrees/chore-<slug>"         # remote only: materialise, then attach
else
  worktree="$(bash "$wt" create chore/<slug>)"   # first run: cut the branch
fi
```

Run every later step in `$worktree`, with every git command as `git -C <worktree>`.

Agents and skills are symlinked into the running harness from the main checkout, so a worktree commit
takes effect only once it is merged — say so in the report rather than implying the running session
already reviews differently.

### 4. Draft the change

Read every target file the table names before drafting, then write the smallest change that would
have caught the finding, in the shape its owner already uses:

- **A new check** — the review skill's `references/`: the slice whose trigger matches the finding,
  as a numbered item stating the property the code must satisfy. A finding no slice covers adds a row
  to `SKILL.md`'s check index, and a new slice only when it stands on its own. **Bump that slice's
  count in `src/agentic/devteam/tests/review_steps_tests.bats`** — the inventory there pins each
  slice's exact number of checks, so a check added without it fails the suite.
- **Never a workflow step for a check.** The numbered steps are the procedure a review runs in order;
  a check is a property to verify against the diff. Routing a gap to the step list is what left the
  skill with two overlapping enumerations of the same checks. A gap that genuinely adds a **stage** —
  the review now runs a step it did not before — may be a step, but only by moving the depth it brings
  into the slice that covers it, so the body stays inside its budget. A property that is already an
  ordered step stays one: put its depth in the slice and leave the step where it is, never listing the
  same property twice.
- **A strengthened check** — extend the existing section with the verification step that was missing.
- **A behaviour rule** — a bullet in the reviewer's `Responsibilities` or `MUST`, for how it works or
  reports rather than what it inspects.
- **A loop mechanic** — the shape the loop skill it touches already uses.

State the property to verify, not the incident that revealed it. One gap, one change: two findings
that reduce to the same check are one check.

### 5. Final pass over the changed files

Re-read **every file the change touched** end to end — not the diff — and remove what the
accumulation left behind:

- **Inconsistencies** — a rule the new check contradicts, a term used two ways, a count or a
  cross-reference that no longer matches.
- **Redundancies and duplications** — one property asserted twice in different words: keep the
  stronger statement, fold the new detail into the existing check, and delete the other.
- **Ambiguities** — a predicate a reader can read two ways, an unstated scope, a term used before it
  is defined.

Renumber whatever moved and keep the numbering contiguous: a list with a gap reads as a lost rule.

**Keep the body inside its budget.** `SKILL.md` stays under 500 lines — the ceiling
`devbot:create-skill` sets. That skill also recommends under 5,000 tokens and this file runs higher,
because the numbered procedure has to be read whole; the line ceiling is the rule enforced here, not a
licence to grow. A step list that grows means checks are landing in the wrong owner: move them to a
slice rather than editing the ceiling.

**Keep every property** — a pass that deletes a check to tidy the file has broken the skill, and that
is worse than the repetition it removed.

### 6. Publish

Commit each gap atomically with a Conventional Commit (`devbot:git-commits`), the final pass included.
In the finish flow, publish directly — the wrap-up is unattended. On a standalone invocation, present
the result as one line per gap — the generalized check, the target file, and the change in a clause —
and ask once whether to **push and publish**; on a refusal, leave the commits on the local branch,
name the branch and the worktree, and stop there.

Write the body first — the tool refuses without one, because this body cannot be derived from the
branch — with one short section per change: what the external evidence showed, why the current
instructions miss it, and the file that now covers it.

```bash
body="$(mktemp -d)/body.md"
cat >"$body" <<'EOF'
<one short section per change>
EOF
devbot tool gh-pr-open --type review-improvement --body-file "$body" --cwd "$worktree"
```

`--type review-improvement` fixes the repository and the standing title, and the tool owns the push,
the creation and the append on the branch step 3 selected: it opens the pull request when step 3 found
none, appends to the one it found otherwise, and prints the URL, `"pr": "opened"` or `"appended"`,
`"body"` and `"twins"`. It never requests a review, and `gh-pr-open --help` carries the overrides —
`--remote` for a branch that must go elsewhere, `--repo` for another repository.

The title is fixed:

```text
chore(improve-reviews): improve review skill
```

It does not restate the gaps and is not composed from the commits: it is the standing home for this
kind of change, so a later session finds the open one.

An append leaves the standing pull request's body as it is and reports `"body": "unchanged"` — say so
in the report, because the body written for the latest gaps was not recorded.

Never merge it, and write no memory note: its review belongs to the human, and the finish flow's
memory capture has already run and stays the last write to the vault.

### 7. Report

Report the pull request URL and what it would catch, and say that the rules take effect once merged.
Count the standing pull request's commits (`gh pr view <pr> --json commits --jq '.commits | length'`)
and recommend merging it when the count is **greater than 10**. When nothing survived step 2's
filter, say so in one line and stop: an unchanged reviewer is a valid outcome.
