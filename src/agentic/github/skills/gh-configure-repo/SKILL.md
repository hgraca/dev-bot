---
name: devbot:gh-configure-repo
description: "Use when protecting a branch of an existing GitHub repository — the default branch, branch protection, a required PR on main, a required status check — or resetting its merge settings and rulesets. Triggers on 'protect the default branch', 'set branch protection', 'require a PR on main', 'require a status check', 'ruleset', 'gh-configure-repo'."
---

# Configure Repository

Reset an existing GitHub repository to the devbot standard through the
`gh-configure-repo` tool: pull-request merge settings, merged-branch cleanup,
and **two** default-branch rulesets carrying the checks already in force. The
tool owns the definition of that standard, so this skill never hand-builds a
ruleset payload — and never calls the GitHub API itself to change one.

The two rulesets split enforcement from the escape hatch:

- **`<name>`** (default `default-branch`) — `deletion`, `non_fast_forward`,
  `pull_request` (one approval, conversation resolution). This is the ruleset the
  override applies to.
- **`<name>-checks`** (default `default-branch-checks`) — the required status
  checks, and **no bypass actor at all**. An override can skip the review, but it
  can never merge a red check: the checks side is a hard gate in every
  `--bypass` mode.

Splitting them is why a bypass on a required check is impossible: a ruleset's
bypass actors bypass every rule in that ruleset, so the checks must live on a
ruleset that has none.

## When to Apply

- The user asks to **protect the default branch**, set **branch protection**, or
  **require a PR on main** for a repository that already exists.
- The user asks to gate merges on CI — **require a status check** — or to change
  a **ruleset**.
- The user asks to reset or standardise a repository's merge settings, its
  merged-branch cleanup, or its rulesets.

Creating the repository is `devbot:gh-create-repo`, which runs this tool once the
repository exists. Opening the pull request is `devbot:gh-create-pr`.

## Preconditions

- `gh` installed and authenticated (`gh auth status`), and `jq` installed — the
  tool parses every response with it.
- **Admin permission on the repository.** It is the tool's first hard stop: it
  refuses anything less, because everything it writes is a repository setting.
- The repository exists and already has the branch you mean to protect. A
  ruleset cannot target a branch that is not there.
- In a polyrepo project, resolve the **owning project**
  (`devbot tool project-for-path <path>`) and run every command there.

## Procedure

Progress:

- [ ] Step 1: Check the plan can carry rulesets at all
- [ ] Step 2: Dry run and read the plan
- [ ] Step 3: Apply
- [ ] Step 4: Require the checks the jobs actually report
- [ ] Step 5: Prove the gate lets a real pull request through

### Step 1 — Check the plan first

A private repository on a **free plan** has neither rulesets nor classic branch
protection: every read and write against them answers **403**. The tool reports
GitHub's own message rather than dying in `jq`, but the answer is still "your
plan forbids this".

```bash
gh api "repos/<owner>/<name>/rulesets"
```

No flag fixes it. The repository needs a paid plan — **GitHub Pro** for a
personal account, **Team** or **Enterprise** for an organisation. Ownership does
not stand in for a plan: a private repository in a **Free organisation** answers
the same 403, so moving it into an org changes nothing.

### Step 2 — Dry run, which is the default

```bash
devbot tool gh-configure-repo <owner>/<name>
```

It is a **dry run by default**: it prints the plan — merge settings, the ruleset
it would write, the bypass actor, and what happens to classic protection — and
writes nothing. `--apply` is what writes.

Read four things in the plan:

- the branch it targets (detected, or `--default-branch <name>`);
- the checks it carries in from rules already in force;
- whether **legacy classic protection** is present;
- any **other repository ruleset** that also applies. Rulesets layer too, and a
  second one targeting the branch is the usual reason a merge stays blocked
  after the tool said it applied. `--reset-other-rulesets` deletes those, after
  sweeping their required checks into the new ruleset.

Classic protection layers with the ruleset and the most restrictive rule wins,
so a leftover one defeats the override for the write-role actors the override
exists for. Admins are defeated too, but only when the classic rule enables
**Do not allow bypassing the above settings** — by default a classic rule's
restrictions do not apply to admins at all.

**`--remove-classic-protection` carries less than it looks.** Only the required
status checks and their strict flag move into the ruleset. The approval count is
reset to 1 (the ruleset hardcodes it), and the review settings beyond that count
go with it: code-owner reviews, stale-review dismissal, last-push approval, and
the dismissal and bypass allowances. So do signed commits, linear history, admin
enforcement, push restrictions, merge queue, required deployments, lock branch,
fork syncing, and the force-push and deletion allowances. Read the classic rule
first (`gh api repos/<owner>/<name>/branches/<branch>/protection`) and say in the
run what is about to be lost.

### Step 3 — Apply

```bash
devbot tool gh-configure-repo <owner>/<name> --apply
```

It is idempotent: a second run updates in place with an identical body. It reads
the effective rules and the override role back from the API and fails if the
configuration did not take effect, so there is no manual verification step here.

### Step 4 — Require the checks the jobs report

```bash
devbot tool gh-configure-repo <owner>/<name> --apply --required-check "<context>"
```

Repeatable, and merged with the checks the ruleset already carries.

The `<context>` is the **check run's** context — the job's `name:` in the
workflow, not the workflow's own name. Read it off a real pull request
(`gh pr checks <pr> --repo <owner>/<name>`) rather than from the file.

### Step 5 — Prove the gate lets a real pull request through

A required check that has **never run on a pull request** gates every pull
request until it does: GitHub lists it as expected and leaves the PR
unmergeable, with no failure to point at. Close and reopen the pull request to
fire a `pull_request` event without adding a commit:

```bash
gh pr close <pr> --repo <owner>/<name> && gh pr reopen <pr> --repo <owner>/<name>
```

That fires the run only when the workflow triggers on `pull_request` — a
`reopened` event is a `pull_request` activity. A check its workflow only
produces on `push`, or one whose `pull_request` trigger filters the reopened
pull request out, needs something else: push a commit (an empty one works,
`git commit --allow-empty`), or change the workflow to trigger on
`pull_request`.

Then confirm the requirement and the merge state:

```bash
gh pr view <pr> --repo <owner>/<name> --json mergeable,mergeStateStatus
```

## Choosing the override

Pass `--bypass` (default `pull-request`) and `--bypass-role` (default `write`).
It sets the bypass on the **PR ruleset only** — the checks ruleset never carries
one, so required status checks stay a hard gate in every mode:

| `--bypass`     | Who can skip the review (required checks still must pass)                          |
| -------------- | ---------------------------------------------------------------------------------- |
| `pull-request` | a PR is still mandatory, but it can be merged without the approval                 |
| `always`       | the branch can also be pushed to directly (a direct push still needs green checks) |
| `none`         | nobody can skip the review — a hard gate on both rulesets                          |

The set is closed: a value outside those three is a usage error, so there is no
silent-exemption mode.

**A solo maintainer needs the defaults.** GitHub forbids approving your own pull
request, so `--bypass none` — or an approval requirement nobody can bypass —
locks the only maintainer out of merging their own work. Say the override out
loud when applying:

```bash
devbot tool gh-configure-repo <owner>/<name> --apply --bypass-role write --bypass pull-request
```

Only `write`, `maintain` and `admin` can be bypass actors; `read` and `triage`
are refused by name. A numeric id is passed to the API unvalidated, so prefer the
name over `--bypass-role-id 1`.

## Gotchas

- **Free plan, private repository: 403.** Neither rulesets nor classic
  protection exist. Check it first (Step 1) — no flag grants the feature, and
  moving the repository into a Free organisation does not either.
- **The tool needs admin permission** and stops before anything else without it.
- **Dry run is the default.** Nothing is written without `--apply`. A run that
  changed nothing was a dry run, not a broken tool.
- **Require the check run's context, not the workflow's name.** The job's
  `name:` is what reports, so a context taken from the workflow's `name:` waits
  forever.
- **A required check that has never reported blocks the pull request.** Close
  and reopen it for the `pull_request` event without adding a commit — and when
  the workflow only runs on `push`, push instead.
- **`--remove-classic-protection` silently downgrades what classic protection
  held**: the approval count is reset to 1, and signed commits, linear history
  and admin enforcement are dropped outright. Read the classic rule before
  deleting it.
- **When the run carries at least one required check, and no classic protection
  supplies the strict flag, the tool forces
  `strict_required_status_checks_policy: true`** — every branch must be up to
  date with the default before it can merge. There is no flag to turn it off;
  an existing ruleset's value is preserved. When that is not wanted, say so
  rather than hand-building a payload around the tool.
- **Other repository rulesets layer too.** A merge still blocked after a
  successful apply usually means a second ruleset targets the branch;
  `--reset-other-rulesets` deletes it.
- **`--bypass none` is a hard gate.** Nobody can override it, administrators
  included.
- **The override skips the review, never the checks.** Required status checks
  live on `<name>-checks`, which carries no bypass actor, so even an override
  cannot merge a red check. Say that plainly: the override skips review, not CI.
- **The override is a ceiling on review enforcement, not the default path.** With
  a bypass in place, review is a convention with an audit record — do not
  describe such a branch as "protected against unreviewed merges".
- **"Allow comments on individual commits" is not settable through the API.**
  The tool reports it as a manual step.

## See also

- `gh-configure-repo` tool — the whole standard, and how it is applied
- `devbot:gh-create-repo` — creating the repository this skill then configures
- `devbot:gh-create-pr` — the first pull request against the new default branch
- GitHub's _About protected branches_ and _About rulesets_ — the plan matrix and
  the layering rules the gotchas above rest on
