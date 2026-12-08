---
date: 2026-10-27
keywords: ["git", "github", "rebase-merge", "merge-commit"]
aliases: ["can't be rebased", "branch cannot be rebased"]
---

## GitHub refuses rebase-merge on a branch containing a merge commit

Anything that leaves a merge commit on a branch — resolving a conflict by merging `main` in, for
example — makes the PR's **"Rebase and merge"** button fail with "This branch can't be rebased", and
`gh pr merge --rebase` with the same message. `--admin` does not help: it overrides required reviews and
checks, not the merge-method constraint. The repo setting `allow_rebase_merge: true` is irrelevant
here; the restriction is per-branch.

The options when that happens are **squash** (`--squash`), **merge commit** (`--merge`), or removing the
merge commit first:

```bash
git fetch origin main
git rebase origin/main     # drops the merge commit, replays your commits
git push --force-with-lease origin <branch>
```

So if a branch may need rebase-merge, resolve conflicts by rebasing rather than merging — and if
force-push is unavailable in the environment, accept that squash is the only route and say so before
the merge attempt.
