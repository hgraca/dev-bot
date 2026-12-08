---
date: 2026-11-23
keywords: ["github", "gh api", "graphql", "review thread", "copilot review"]
aliases: ["gh api -f sends a string", "Could not coerce value to Int", "reply to a review comment 404"]
trigger-on: ["gh-api-invocation", "copilot-review-loop"]
---

## `gh api -f` sends strings, so GraphQL `Int!` variables need `-F`

Two mistakes cost a round of the Copilot review loop, both silent-ish:

- `gh api graphql -f pr=181` sends `"181"` as a **string**, so a query declaring `$pr: Int!` fails with `Could not coerce value "181" to Int`. Use `-F pr=181` (typed) for numeric variables, or inline the literal in the query.
- Replying to an inline review comment needs the **pull number in the path**: `POST /repos/{owner}/{repo}/pulls/{pr}/comments/{comment_id}/replies`. Omitting `/pulls/{pr}` gives a bare `404 Not Found` that reads like a permissions problem.
- Resolving the thread is a separate GraphQL mutation and needs the thread's node ID, not the comment's: query `pullRequest(number: N) { reviewThreads { nodes { id comments(first:1) { nodes { databaseId } } } } }`, match on `databaseId`, then `mutation { resolveReviewThread(input: {threadId: $t}) { thread { isResolved } } }`.

Also relevant to the same loop: `devbot tool pr-open` passes no `--head`, and from a linked worktree `gh pr create` aborts with `you must first push the current branch to a remote` even when the branch is pushed — pass `--head <owner>:<branch>` explicitly. A PR opened against a **stale** local `origin/main` also shows `mergeable: CONFLICTING` against the real base even though the branch contains its local remote-tracking ref; confirm the base with `git ls-remote origin refs/heads/main` before assuming a real conflict.
