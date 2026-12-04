---
date: 2026-12-04
keywords: ["git", "git-worktree", "diagnosis", "origin-main"]
aliases: ["stale main checkout", "wrong branch diagnosis"]
trigger-on: ["git-worktree"]
---

## Diagnose against `origin/<default>`, never the checked-out tree

A main checkout parked on an old or feature branch answers questions about the past. Reading a compose file there reported a hardcoded `name:` that had been rewritten six weeks earlier on `origin/main`, and a fix was then planned for a defect that no longer existed — the workaround built on it cost a rebuild and a container round-trip. Before concluding a file is wrong, read what the default branch actually holds (`git show origin/main:<path>`) and check whether the current branch is behind it. A worktree cut from `origin/<default>` that disagrees with the main checkout is the strongest hint that the checkout is stale, not that the worktree is wrong.
