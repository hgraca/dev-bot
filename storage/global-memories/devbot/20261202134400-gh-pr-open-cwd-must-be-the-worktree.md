---
date: 2026-12-02
keywords: ["devbot", "gh-pr-open", "worktree", "cwd"]
aliases: ["gh-pr-open FATAL push failed", "non-fast-forward on pr open"]
---

## `gh-pr-open --cwd` must be the worktree, not the repository root

`devbot tool gh-pr-open` resolves the branch, the remote and the head from the checkout given to
`--cwd`, then pushes that branch before creating the pull request. Pointing `--cwd` at the
repository's **main checkout** makes it act on whatever branch that checkout has checked out —
usually a stale default branch — so the call dies with
`FATAL: push failed: ! [rejected] master -> master (non-fast-forward)` and no pull request is
created. Pass the linked worktree's path (`<repo>/.agents/worktrees/<slug>`), which is where the
task branch is actually checked out; the earlier `worktree.sh push` has already published the
branch, so the tool then reports `"push": "already up to date"` and opens the PR normally.
