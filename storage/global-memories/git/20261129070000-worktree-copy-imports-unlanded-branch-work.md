---
date: 2026-11-29
keywords: ["git", "worktree", "unlanded-branch", "commit-scope"]
trigger-on: ["worktree-copy-main-checkout-file", "commit-carries-unrelated-branch"]
---

## Copying a file from a checkout on an unlanded branch imports that branch into your commit

`worktree.sh create` cuts the branch from `origin/<default>`, but the main checkout can be sitting on an
unpushed feature branch. Copying a whole file from that checkout into the worktree carries **that branch's
version** into the commit, so the diff shows another feature's insertions beside your own change and the
pull request ships work nobody reviewed for it.

Hit while fixing a five-line popup bug: `SiteHeader.astro` copied from a checkout on
`feat/instant-signout` produced a 28-insertion commit that reverted the sign-out popup and re-applied the
instant-signout feature — invisible until the diff was read.

Diff every copied file against the base before committing — `git -C <worktree> diff origin/<default> --
<file>` — and when the diff is larger than the change you made, restore the base copy
(`git -C <worktree> checkout origin/<default> -- <file>`) and re-apply only your own hunks. Copying
whole files is safe when the checkout is on the default branch and clean.
