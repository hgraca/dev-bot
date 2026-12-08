---
date: 2026-11-03
keywords: ["git", "divergence", "cherry", "reset", "rebase"]
aliases: ["divergent branches", "local ahead and behind", "patch-equivalent commits"]
trigger-on: ["git-diverged-branches", "git-reset-hard"]
---

## `git cherry` before `git reset` — a diverged branch is usually a rewritten copy

When `git pull` refuses with "divergent branches" and `git log` shows the same commit subjects on both sides under different SHAs, the local branch is almost certainly a rewritten copy of the remote (a rebase or squash-merge happened elsewhere) and holds no unique work. `git cherry -v origin/main main` is the definitive test: a `-` prefix means that local commit's patch already exists upstream; `+` means it genuinely does not. All `-` and nothing to lose means `git branch backup/<date> && git stash push -- <local-edits> && git reset --hard origin/main && git stash pop` is safe, and the backup branch makes it reversible if the reading was wrong. Do not judge by subject alone — identical subjects with different SHAs are exactly what a rebase produces, but only `git cherry` proves the patches match. Check `git diff --name-status main origin/main` afterwards to see what the remote-only commits actually contain.
