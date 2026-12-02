---
date: 2026-12-02
keywords: ["git", "shallow", "merge-base", "worktree"]
aliases: ["grafted origin", "shallow clone diff fails"]
trigger-on: ["git-shallow-clone"]
---

## A shallow clone grafted at the default branch makes `origin/main...HEAD` fatal

When a repository is shallow and the graft lands on the default branch itself, `git merge-base origin/main HEAD` returns nothing, `git diff origin/main...HEAD` fails with no merge base, and `git log origin/main..HEAD` prints the entire history instead of the branch's commits — a rebase onto `origin/main` then replays thousands of commits. The trigger is a fetch that advances `origin/main` in a shallow clone: the new tip arrives without ancestors, so it is no longer an ancestor of a branch cut from the old tip.

Confirm with `git rev-parse --is-shallow-repository` and `cat "$(git rev-parse --git-path shallow)"`. Until `git fetch --unshallow origin` restores the ancestry, base a squash on the branch's own first parent or its recorded base commit, and treat `origin/main` as unreliable for range maths.
