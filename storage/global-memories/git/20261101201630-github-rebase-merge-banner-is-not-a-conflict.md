---
date: 2026-11-01
keywords: ["git", "github", "pull-request", "rebase", "merge-conflict", "gh-cli"]
trigger-on: ["pull-request-merge", "rebase-and-merge"]
---

## "This branch cannot be rebased due to conflicts" is about the merge button, not a conflict

A PR page that says _"This branch cannot be rebased due to conflicts"_ is describing the **Rebase and merge** option and nothing else: GitHub cannot replay a branch that already contains merge commits (for example after merging `main` into the feature branch), so the rebase button is disabled. A normal merge and a squash merge are usually still fine, and the PR is not blocked.

Check the actual state instead of reading the banner:

```sh
gh pr view <n> --json mergeable,mergeStateStatus   # MERGEABLE + CLEAN means it merges
git log --oneline HEAD..origin/main                # empty: main is already an ancestor
git merge-tree --write-tree HEAD origin/main       # prints conflicted files, if any
```

`mergeStateStatus: UNSTABLE` only means a check is still running; `mergeable: UNKNOWN` is GitHub recomputing after a push — wait and re-query rather than reaching for a rebase. Squash-merging keeps the PR title as the commit subject, so the branch's merge commits disappear anyway.
