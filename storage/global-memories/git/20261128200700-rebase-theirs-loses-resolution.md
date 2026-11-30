---
date: 2026-11-28
keywords: ["git", "rebase", "conflict", "theirs"]
aliases: ["rebase dropped content", "tree hash check after rewrite"]
---

## A rebase resolved with a blanket `--theirs` can silently drop content — compare tree hashes

Replaying a long branch onto an updated default branch, resolving every conflict with `git checkout --theirs` (our commit) is not content-preserving: main's version of a file that both sides changed is discarded in the commits that conflict, and later commits do not restore it. Take `git rev-parse HEAD^{tree}` before the rewrite and compare it after; a differing hash names exactly what was lost (`git diff <old-head> HEAD --stat`). The check is cheap, catches the loss in one command, and works for a squash as well as a rebase.
