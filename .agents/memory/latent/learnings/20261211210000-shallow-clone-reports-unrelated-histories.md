---
date: 2026-12-11
keywords: ["git", "shallow-clone", "merge-base", "rev-list"]
aliases: ["ahead 1999 behind 6", "unrelated histories", "git rev-parse --is-shallow-repository"]
---

# A shallow clone reports unrelated histories, so ahead/behind counts mean nothing

`git rev-list --count origin/main..HEAD` and `git merge-base HEAD origin/main` are only meaningful when both sides share their history. A shallow clone truncates it at `.git/shallow`, so a fetch brings a grafted `origin/main` that shares no ancestor with the local branch: the counts balloon in both directions (this repo once reported "6 behind, 1999 ahead") and `git merge-base` prints nothing at all — which reads exactly like a genuinely diverged branch.

Check `git rev-parse --is-shallow-repository` (or `ls .git/shallow`) before concluding anything from those numbers. A fast-forward rule must not fire on them: in a shallow checkout the safe move is to leave the main checkout alone and cut new work from `origin/<default>` instead, since `git worktree add` needs a commit, not ancestry. `git fetch --unshallow` restores real history when a comparison is genuinely needed.
