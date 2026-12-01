---
date: 2026-11-30
keywords: ["devbot", "pr-watch", "github", "merge-state"]
---

## `pr-watch --until green` exits 4 on a pull request that is already merged

`--until green` only accepts open pull requests. The watcher checks the PR state before entering the polling loop, so an already merged pull request exits `2` with no digest. Read the PR state first and stop rather than re-running the wait; exit `4` is reserved for an open PR whose merge gate never becomes ready.
