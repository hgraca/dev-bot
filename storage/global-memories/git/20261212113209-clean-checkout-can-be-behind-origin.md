---
date: 2026-12-12
keywords: ["git", "behind-origin", "fast-forward", "squash-merge"]
aliases: ["stale checkout", "local behind remote", "clean status but behind"]
---

## A clean checkout can be far behind origin; fast-forward before assessing

`git status` reporting a clean tree and `git log --oneline -5` showing plausible commits do not mean the checkout is current. A local default branch can sit many commits behind `origin/<default>` while looking healthy, and a squash-merged feature's commits never become ancestors of it — so `git branch --contains <pr-head>` returns nothing and reading only the local log makes merged work look absent. Before judging whether a branch or pull request has landed, run `git fetch --prune origin` and `git rev-list --left-right --count <default>...origin/<default>`; a `0 N` result means fast-forward with `git pull --ff-only` (safe when the branch is checked out, clean and behind), then re-read the files. Never conclude "not merged" or "still open" from a checkout you did not first bring current.
