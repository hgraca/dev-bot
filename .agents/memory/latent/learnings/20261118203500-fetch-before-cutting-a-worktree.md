---
date: 2026-11-18
keywords: ["worktree", "git", "origin/main", "stale", "rebase", "conflict"]
---

## Fetch before cutting a worktree, or spend the session resolving conflicts

`worktree.sh create <branch>` cuts from the **local** `origin/<default>` ref, which is only as fresh
as the last fetch. In one session a branch was cut from a stale `origin/main` that predated a PR the
user had just merged. The result was not a clean failure: the new branch silently lacked that PR's
work, so two things went wrong at once.

- New code conflicted with code that already existed on the real `main`, producing four conflict
  hunks that had to be hand-merged (each was my addition against the missing one, so "keep both"
  was right — but only after reading each).
- Test fixtures written against the _new_ shape failed against the old one, and the reason was not
  obvious: the tests were correct for the code the branch should have had.

The cost is not the conflict resolution; it is the false start and the risk of resolving a conflict in
the wrong direction on a base that is not what will be reviewed.

**Rule:** run `git fetch origin` immediately before `worktree.sh create`, and if the branch already
exists, check `git merge-base --is-ancestor <base> origin/main` before assuming the base is current.
When a session has been idle across a merge, re-check `origin/main` before any rebase or squash: the
head written into a force-push command must be the remote's real head or the lease fails.
