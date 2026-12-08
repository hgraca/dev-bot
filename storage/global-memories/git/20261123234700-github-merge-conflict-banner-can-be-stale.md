---
date: 2026-11-23
keywords: ["git", "github", "merge-conflict", "pull-request"]
trigger-on: ["pr-merge-conflict"]
---

## A resolved conflict can still show "Merge conflicts" on the PR

After merging the base branch into a PR branch locally and pushing, GitHub's API can report `mergeable: true` / `mergeable_state: clean` while the pull-request page still shows a "Merge conflicts" banner through a hard refresh. The banner is cached and nothing in the UI invalidates it. Confirm the truth rather than trusting the page: `git merge-base --is-ancestor origin/main HEAD` must exit 0 (if the base is an ancestor, a content conflict is impossible), and `git merge-tree --write-tree origin/main HEAD` exits 0 with no conflict markers. If both agree it is clean, clear the banner by rebuilding the branch as a single commit on top of the base — `git reset --soft origin/main` keeps the tree, `git commit` produces one commit, and a force-push with a lease makes GitHub recompute from scratch. Closing and reopening the PR also forces a recompute, but it does not collapse a branch carrying a merge commit, which is what keeps confusing it.
