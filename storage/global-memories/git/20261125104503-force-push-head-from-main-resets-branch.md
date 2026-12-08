---
date: 2026-11-25
keywords: ["git", "force-with-lease", "worktree", "head-ref", "pull-request"]
trigger-on: ["force-push-branch", "squash-before-merge"]
---

## `git push --force-with-lease … origin HEAD:<branch>` from a checkout on main resets the branch — and GitHub closes the PR

The lease protects against someone else's push, not against the wrong source. Run from the main checkout (HEAD = `main`), `origin HEAD:feature/x` writes main's own commit onto the branch: the branch then has zero commits ahead of the base, and GitHub **closes** the pull request immediately (`head_ref_force_pushed` and `closed` land on the same second, PR shows 0 commits). The commits are not lost — the worktree still holds them — but the PR has to be reopened after the branch is pushed again, and the reopen only works once the branch has commits. Always `cd` into the worktree that owns the branch and confirm `git rev-parse --abbrev-ref HEAD` is the feature branch before publishing a rewrite; a force-push whose output says "Everything up-to-date" is the same warning sign, because it means HEAD and the remote agreed for the wrong reason.
