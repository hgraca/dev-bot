---
date: 2026-12-09
keywords: ["devbot", "worktree", "git-worktrees", "branch"]
aliases: ["resume refused", "existing remote branch worktree"]
trigger-on: ["git-worktrees", "worktree-create"]
---

## Working an existing remote-only branch under the worktrees workflow

Under the `worktrees` workflow, `worktree.sh resume <branch>` refuses outright — it exists only for
`branch-fallback-worktrees` — and `worktree.sh create <branch> --existing` refuses when the branch
exists only on the remote, because it demands a local branch. To continue a pushed branch in its own
worktree, fetch it and create with the remote ref as the base: `git fetch origin <branch>` then
`worktree.sh create <branch> --base origin/<branch>`. The result is a worktree on a local branch of
the same name with no upstream configured, so `git push` needs an explicit
`git push origin HEAD:<branch>`, and `git branch --set-upstream-to=origin/<branch>` makes later
pushes plain.
