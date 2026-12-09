---
name: devbot:gh-create-pr
description: Open a pull request from a branch onto the default branch
---

Open a pull request for the branch below onto the repository's default branch, following the
`devbot:gh-create-pr` skill.

Branch: $1

If no branch is given, use the current branch.

## Steps

1. Resolve the branch: `$1` when provided, otherwise the current branch
   (`git rev-parse --abbrev-ref HEAD`).
2. Determine the default branch, then gather what the PR is about:
   `gh repo view --json defaultBranchRef --jq .defaultBranchRef.name`, then
   `git log <default>..<branch>` and `git diff <default>...<branch>`.
3. **Local review gate — the question, not the run.** When no local review of this changeset has been
   made, include in this round the question whether to run it first (offer yes). An automatic run has
   nobody to ask, and each answers in its own terms: `devbot:auto-dev` takes yes, while
   `devbot:full-review-loop` answers **already made** — its step 1 is that review, so step 7 does not
   repeat it. Nothing is written here: the review runs in step 7, after the plan is approved, so it
   cannot mutate the branch before the user has seen what will be created.
4. Ask the user, in one round:
   - **Ticket ID** — the session's resolved Jira ticket when there is one (`devbot:jira-workflow`),
     otherwise ask. When the branch name carries one (e.g. `feature/ABC-123-foo` → `ABC-123`),
     offer it as the default. A ticket means the title must be prefixed with its key.
   - **Assignee** — set the user as the PR assignee?
   - **State** — ready for review, or draft?

   Do not ask about the Copilot review as its own question: it runs by default once the PR exists
   (step 8), and the plan in step 6 states it — that approval is where the human may say to skip it.
   Use the harness's question tool when it has one; otherwise ask in plain text.

5. Compose the title and body per the `devbot:gh-create-pr` skill.
6. Show the user exactly what will happen — base branch, head branch, title, body, ready/draft,
   assignee, whether the branch will be pushed, whether the local review will run first, and that the
   Copilot review loop will run once the PR exists — and **wait for explicit approval**. That approval
   is the remote loop's only opt-out: it runs unless the approval says to skip it. Carry the answer
   into step 8. In an automatic run (`devbot:auto-dev`, `devbot:full-review-loop`)
   there is nobody to wait for: state the plan and continue.
7. On approval: run the local review when step 3 answered yes — the review pass
   `devbot:software-development` step 5 defines — addressing every finding as a fixup and squashing
   the fixups into their targets (`devbot:git-fixup-commits`). A review can change what ships: re-read
   `git diff <default>...<branch>` after the squash and refresh the body — and the title, when the
   scope moved — so the description matches the code that lands. Then push the branch if it has no
   upstream (`git push -u origin <branch>`), and create the PR **without a reviewer** — it opens
   unreviewed by Copilot by design. The `gh-pr-open` tool does the push, the creation and the
   assignee step 4 chose, in that order and in one call (`devbot tool gh-pr-open …` when the
   harness has not reloaded it):

   ```bash
   gh-pr-open --title '<title>' --body-file <body-file> --base <default> [--draft] [--assignee @me] --no-review
   ```

   `--assignee` carries step 4's answer: leave it off when the user said no. The tool assigns after
   creating, so a refused login costs the assignment, not the pull request.

   Fall back to `gh pr create --base <default> --head <branch> --title '<title>' --body '<body>' [--draft]` when the tool is unavailable, then assign it with `gh pr edit <url> --add-assignee @me` — never `--assignee` on the create itself, which aborts the whole creation on a host that validates the login first.

8. Request the Copilot review and run the loop — it runs **by default**, in an interactive session
   and an automatic run alike; skip it only when the human said so for this pull request, and stop at
   the URL only when the opening caller took the loop over (the skill's One handover paragraph).
   Request the
   review through the GraphQL mutation — it is the only path that registers a bot reviewer;
   `gh pr edit --add-reviewer @copilot` exits 0 while requesting nobody:

   ```bash
   bot_id="$(gh api 'users/copilot-pull-request-reviewer%5Bbot%5D' --jq .node_id)"
   pr_id="$(gh pr view <url> --json id --jq .id)"
   gh api graphql -f query='mutation($pr: ID!, $bot: ID!) { requestReviews(input: {pullRequestId: $pr, botIds: [$bot]}) { clientMutationId } }' \
     -f pr="$pr_id" -f bot="$bot_id"
   ```

   Confirm it registered before looping — the mutation's exit code is not proof, so wait one second
   (`sleep 1`) and check the PR timeline for a `review_requested` event (see the skill's Copilot
   review section). Then run `devbot:gh-review-loop` until a review introduces no new findings and
   the required checks are green. When the human said to skip it, stop at the URL.

9. Print the PR URL.

## Must not

- Do not create the PR before the user approves the plan.
- Do not create the PR while a local review has neither been made nor offered, or while fixups are
  still unsquashed.
- Do not force-push by hand — it is blocked. The pre-merge squash is published through the
  `git-force-push` tool when the project sets `workspace.allow_force_push`, otherwise by the human
  (`devbot:git-fixup-commits`).
- Do not pass `--reviewer` to `gh pr create` — a rejected reviewer aborts creation.
- Do not use `gh pr edit --add-reviewer @copilot` — it registers nobody; use the GraphQL mutation.
- Do not request a Copilot review at creation: the PR opens without a reviewer, and the loop is
  requested immediately after it exists — unless the human said to skip it, or it is a finish-flow
  publisher's pull request.
