---
name: devbot:gh-create-pr
description: "Use when opening a pull request from a branch. Triggers on 'open a PR', 'create a pull request', 'raise a PR'."
---

# Open PR

Open a pull request from a branch onto the repository's default branch with the GitHub CLI (`gh`). The
PR description follows the same rules as a commit message — see `devbot:git-commits`.

## When to Apply

- The `gh-create-pr` command asks for a pull request to be opened.
- The user asks to open, create, or raise a pull request from a branch.

## Preconditions

- `gh` is installed and authenticated (`gh auth status`). If it is not, stop and say so — do not
  guess at credentials.
- The head branch exists and holds the commits the PR is for.
- The head branch carries no fixup!, squash! or amend! commit. A pull request opened from one is a
  hand-back of unfolded history: fold them first (`devbot:git-fixup-commits`, its PR stage) and open
  the pull request from the fixed head. The hand-back gate in that skill owns the check, and
  `gh-pr-open` enforces it before creating the pull request — a raw `gh pr create` does not.
- In a polyrepo project, resolve the **owning project** of the changeset
  (`devbot tool project-for-path <file>`) and run every command below in it. `cd "$owner"` once
  covers git and `gh`; if you stay in the polyrepo root, pass `git -C "$owner"` to every git
  call and `--repo <owner-slug>` to every `gh` call. The polyrepo root has no remote, so a
  command run there resolves nothing. One PR, one repository.

## Determine the base

The base is the repository's default branch — never assume `main`:

```bash
gh repo view [<owner-slug>] --json defaultBranchRef --jq .defaultBranchRef.name
```

The head is the given branch, or the current one (`git [-C "$owner"] rev-parse --abbrev-ref HEAD`).

## Title

Same rules as a commit subject (`devbot:git-commits`): imperative mood, lowercase start, no trailing
period, at most 72 characters.

When the session has a Jira ticket, the title **must** start with its key — Jira links the pull
request to the issue from the key alone, so the prefix is not cosmetic:

```text
PROJ-1234: add the gh-create-pr command
```

Take the key from the ticket the session resolved (`devbot:jira-workflow`). Only when no ticket
exists, use the bare imperative subject.

**Exception — a pull request that implements none of the session's work.** Wrap-up can open a pull
request in another repository from what the session learned — `devbot:improve-reviewing` does exactly
that against the toolkit repository. The session's ticket tracks work in its own repository, so the
key would link this pull request to an issue it does not implement: use the bare imperative subject,
and that repository's own ticket key only when the improvement has one.

## Body — the why, not the how

The PR body carries the same two lists a commit body does — what the branch addresses and what it does
about it. The diff already shows the how.

```text
Problems:
- <what was wrong, missing, or at risk — ≤72 chars>
- <what was wrong, missing, or at risk — ≤72 chars>

Solutions:
- <what this change does about it — ≤72 chars>
- <what this change does about it — ≤72 chars>
```

One bullet per distinct problem and solution, each ≤72 characters. Base them on the branch's commits
and its diff against the default branch, not on the branch name alone.

For the pull request in the [title exception](#title) — one that implements none of the session's
work — the two lists give way to one short section per change it makes: what the external evidence
showed, why the current instructions miss it, and the file that now covers it.

## Finish-flow publishers

Two skills publish a standing pull request **unattended** from the finish flow: `devbot:commit-memories`
(the captured memory notes) and `devbot:improve-reviewing` (the reviewer gaps a review loop exposed).
They use the title and body rules above, but the approval and local-review gates below do not apply:
their pull request is the review, and they append to their one standing pull request instead of
opening a second. They never merge it.

The publisher runs as `gh-pr-open --type <stream>`, which fixes everything that would otherwise be
composed per session — the title, the repository and (for the memory streams) the body:

| `--type`             | Title                                                                | Repository                    |
| -------------------- | -------------------------------------------------------------------- | ----------------------------- |
| `review-improvement` | `chore(improve-reviews): improve review skill`                       | dev-bot (`DEV_BOT_ROOT`)      |
| `global-memories`    | `chore(global-memories): commit global memories and lessons learned` | dev-bot (`DEV_BOT_ROOT`)      |
| `proj-memories`      | `chore(agents): commit memories and lessons learned`                 | the checkout's own (`origin`) |

```bash
devbot tool gh-pr-open --type global-memories --cwd <checkout>
devbot tool gh-pr-open --type review-improvement --body-file <body> --cwd <checkout>
```

The typed call pushes the branch, opens the standing pull request when none is open, and appends when
one already belongs to the branch — and it **refuses** rather than guessing: a standing pull request
on another branch, a second one under the same title, a push remote that is not the pull request's
repository, a branch heading more than one open pull request, or the repository's default branch is an
error the caller resolves (`--repo` overrides the repository, and the remote must match it). The check
reads the remote's **push** URL, which is where the commits actually go, and refuses a remote with
more than one push destination. It never requests a review: the pull request is the human's to review.

- **`--cwd` is required**, because an MCP call has no working directory of its own: the tool resolves
  the branch, the remote and the head from the checkout it is given, and would otherwise act on the
  directory the harness started it in.
- **`--branch`** names the branch these commits are published as, which a detached worktree needs; the
  tool then pushes `HEAD:<branch>`.
- **`--body-file`** is required for `review-improvement` — that body is per change — and overrides the
  standing body for the memory streams. It applies when the pull request is created: an append leaves
  the standing body untouched and reports `"body": "unchanged"`, so nothing is silently discarded. A
  relative path resolves against `--cwd`, the checkout passed to the call.
- **`"twins"`** in the output names a second standing pull request that appeared between the look-up
  and the creation: report both and leave both open.

## Local review first

A pull request is the wrong place to discover the branch was never reviewed. When no local review
has been made of this changeset, ask the user whether to run it first, and run it on a yes: the
review pass `devbot:software-development` step 5 defines — the changeset is reviewed, every finding
addressed as a fixup (`devbot:address-review`), and the fixups squashed into their targets
(`devbot:git-fixup-commits`). The question is asked while the pull request is being planned, but the
review itself runs only after that plan is approved: it rewrites your commits, and a gate an
unapproved rewrite preceded is not a gate. A no is answered honestly: say that the branch will be
published unreviewed.

A local review can change what ships. Once its fixups are squashed, re-read the diff and refresh the
body — and the title, when the scope moved — before creating the pull request; a description written
against the pre-review diff describes code that no longer exists.

In an automatic run (`devbot:auto-dev`) there is nobody to ask: every loop runs by default, so run
the local review loop and squash, then open the pull request without that gate. A driving run that
already made the local review (`devbot:full-review-loop`) opens the pull request without repeating it.

## Open the PR

**Show the user the full plan and wait for explicit approval before writing anything.** The `gh-create-pr`
command drives this, but the rule holds whenever this skill is used. An unattended run has nobody to
wait for: `devbot:auto-dev` and `devbot:full-review-loop` state the plan and continue.

The `devbot-tools` `gh-pr-open` tool does the commands this section otherwise spells out — push,
create, the assignee when one was chosen, and (on request) the review — in that order and in one
call, and reports the URL:

```bash
gh-pr-open --title '<title>' --body-file <body-file> [--base <default-branch>] [--draft] \
  [--assignee @me] --no-review
```

The finish-flow streams use `--type` in place of `--title` — see
[Finish-flow publishers](#finish-flow-publishers).

- **`--no-review` is the path here**: the pull request opens unreviewed by Copilot, and the loop is
  requested afterwards (see [Copilot review](#copilot-review)). Drop the flag only to request and
  wait in the same call.
- **`--assignee` carries the answer the plan asked for**: `--assignee @me` when the user wanted the
  pull request assigned, omitted when they did not. The tool assigns after the creation, skips a
  login already on the pull request, and reports every step that did not register in its output and
  its exit code — the whole sequence, push to review request, in one call.
- `--draft` when the PR is not ready for review. It takes no `--repo`: it acts on the checkout.
- Its CLI form is `devbot tool gh-pr-open …` — the same script, for a harness that has not reloaded its
  tools. Fall back to the raw command when neither is available, and only from a head the hand-back
  gate reports clean (`origin/<default>..origin/<branch>`) — the raw path enforces nothing:

```bash
gh pr create --base <default-branch> --head <branch> \
  --title '<title>' --body '<body>' [--draft]
gh pr edit <url> --add-assignee @me   # only once the PR exists
```

- **No `--reviewer` there.** A rejected reviewer aborts creation, leaving no PR to repair; Copilot is
  requested after the PR exists (see [Copilot review](#copilot-review)).
- **No `--assignee` there either.** A host that validates the login before creating aborts the whole
  creation on a rejected assignee; assign the PR after it exists, as the second line does.

## Reference the PR by its URL

Reference every pull request by its URL — in a hand-back, a status report, a review summary, a
question, anywhere you name one. Give the full link, never a bare number, `#<number>`, or "the PR":
none of them identifies the repository, so the reader has to go looking.

`gh pr create` prints the URL; `gh pr view <url> --json url` recovers it afterwards. A pull request
that does not exist yet has no URL — name the branch instead.

## Copilot review

The pull request is opened **without a reviewer**. Once it exists, the Copilot review loop
(`devbot:gh-review-loop`) runs **by default** — request the review, then run the loop, in an
interactive session and an automatic run (`devbot:auto-dev`) alike. It is skipped only when the
human said so for this pull request — the plan approval before creation is where they say it — or for
a finish-flow publisher, whose typed publish never
requests a review; nothing else is a reason to skip it. `gh-pr-watch <number>`
requests and waits in one call, so the shorter path is to hand the loop to `devbot:gh-review-loop`,
whose [Wait](../gh-review-loop/SKILL.md#wait) step is that tool.

Request it **after** the PR exists — never as a `gh pr create` flag, because a rejected reviewer
makes `gh` abort creation (`could not request reviewer: '@copilot' not found`) and leaves no PR to
repair.

**One handover.** A caller that owns the squashes runs the loop as its own next step and says so when
it opens the pull request — `devbot:full-review-loop` is the only one today, taking it over at its
step 5. For that caller this step stops at the URL. It is a handover, not a skip: the loop runs once
either way, and nothing else may claim it.

**Use the GraphQL mutation. That is the only way.** `gh pr edit --add-reviewer @copilot` reports
success while requesting nobody — it never registers a bot reviewer — so it is not an option and
must not appear in a command:

```bash
bot_id="$(gh api 'users/copilot-pull-request-reviewer%5Bbot%5D' --jq .node_id)"
pr_id="$(gh pr view <url> --json id --jq .id)"
gh api graphql -f query='mutation($pr: ID!, $bot: ID!) { requestReviews(input: {pullRequestId: $pr, botIds: [$bot]}) { clientMutationId } }' \
  -f pr="$pr_id" -f bot="$bot_id"
```

Resolve both ids on every request — a new PR has no prior Copilot review to read the bot id from.

Then verify, after a **one-second** gap: the mutation's exit code is not proof the review was
queued. Give GitHub a moment to surface the event, then look for a `Copilot` `review_requested`
event in the PR timeline. Page through it — the event can be past the first page:

```bash
sleep 1
gh api --paginate repos/<owner>/<repo>/issues/<number>/timeline \
  --jq '.[] | select(.event=="review_requested" and .requested_reviewer.login=="Copilot") | .created_at' \
  | tail -1
```

`--json reviewRequests` does not list bot reviewers, so it can never confirm this. If no `Copilot`
event appears, report the failure and carry on — a failed request never blocks the PR. Copilot's
effort level is selected in the PR's Reviewers panel, not the CLI — select Lite when the review
should run at that level. Iterating on the review is not this skill's job; the loop lives in
`devbot:gh-review-loop`.

## Must not

- Except the finish-flow publishers and the unattended drivers above, do not open a pull request
  without showing the plan and getting explicit approval.
- Do not force-push by hand — the guards module blocks it, permanently. The pre-merge squash is
  published through the `git-force-push` tool when the project sets `workspace.allow_force_push`,
  otherwise by the human with `--force-with-lease` (see `devbot:git-fixup-commits`).
- Do not compose the title or body from the branch name alone — read the commits and the diff.
- Do not pass `--reviewer` to `gh pr create` — a rejected reviewer aborts creation.
- Do not pass `--assignee` to `gh pr create` — a host that validates the login first aborts the
  whole creation; assign the pull request once it exists.
- Do not use `gh pr edit --add-reviewer @copilot` — it registers nobody; use the GraphQL mutation.
- Except the finish-flow publishers above, do not open a pull request while a local review of the
  changeset has neither been made nor offered, or while fixups are still unsquashed.
- Do not request a Copilot review at creation: the pull request opens without a reviewer, and the
  loop is requested immediately after it exists — unless the human said to skip it, or it is a
  finish-flow publisher's pull request.
