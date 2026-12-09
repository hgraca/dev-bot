---
date: 2026-12-08
keywords: ["git", "pull-request", "rebase", "branch"]
aliases: ["stale base", "PR diff carries merged commits", "branch from branch"]
---

## A new branch cut from an unmerged branch pollutes the next PR's diff after the first one merges

Cutting the next task's branch from the previous task's branch is convenient while both are local, but once the first PR is squash-merged the older commit is no longer an ancestor of the default branch. GitHub then diffs against the merge base, so the second PR shows the first task's changes as its own — a reviewer reads a diff claiming to add things that are already in `main`, and flags scope creep that does not exist. The symptom is concrete: after asking for a small follow-up edit, the PR diff still lists files you never touched, or shows deletions of work that already landed. Before opening a PR, `git fetch && git rebase origin/<default>` and check `git diff --stat origin/<default>` contains only the intended files; the same check catches a missing fetch in long-running worktrees.
