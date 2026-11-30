---
date: 2026-11-29
keywords: ["git", "rebase", "sigpipe", "reflog", "interactive-rebase"]
aliases: ["rebase killed by head", "rebase-merge left behind", "autosquash interrupted"]
---

## Never pipe `git rebase -i` — a closed pipe kills the rebase mid-flight

`git rebase -i --autosquash origin/main | head -20` (or `| tail`, or `| grep` that exits early) looks like a harmless way to preview the todo list, but the `GIT_SEQUENCE_EDITOR` hand-off keeps the rebase running while the consumer of the pipe has already gone: the next write hits `SIGPIPE`, the rebase dies after `checkout`ing the base, and the repository is left on a **detached HEAD at the base commit** with a stale `.git/rebase-merge` directory and the branch ref still pointing at its true tip. A subsequent `git log` in that worktree prints the default branch's history, which reads exactly like the commits were destroyed.

Recovery, in this order: `git rebase --quit` (stops the rebase without touching HEAD or the worktree — `--abort` also resets to `ORIG_HEAD`, which is fine but unnecessary), then `git checkout <branch>`; the branch ref still holds every commit, so nothing is lost. Confirm with `git log --oneline origin/main..HEAD`.

The preview itself needs no pipe: `GIT_SEQUENCE_EDITOR=cat git rebase -i …` prints the todo **and then rebases with it**, so a preview is a rehearsal only if the todo is what you want. To see the plan without running it, inspect `git log --oneline` and rely on autosquash's grouping, or run the rebase with `GIT_SEQUENCE_EDITOR=:` (a no-op editor that keeps the generated todo) and read its progress output unpiped.
