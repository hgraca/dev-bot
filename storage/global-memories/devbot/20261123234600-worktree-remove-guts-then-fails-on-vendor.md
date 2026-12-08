---
date: 2026-11-23
keywords: ["devbot", "worktree", "remove", "vendor"]
trigger-on: ["worktree-teardown"]
---

## `worktree.sh remove` empties the worktree, then reports it could not remove it

Running `worktree.sh remove <branch>` on a linked worktree whose `vendor/` (or `node_modules/`) was hard-linked by `create` deletes every tracked file, unregisters the worktree, and only then fails on the directory — printing `FATAL: remove: could not remove … commit or discard its changes first`. That message is the opposite of what happened: the contents are already gone and nothing was preserved. The cause is the hard-linked dependency directory, whose files were written by the Docker container under a different uid, so the host user cannot unlink them. Treat the FATAL as "the directory survived, the contents did not": check `git worktree list` (the entry is gone) and `ls .agents/worktrees/`, then delete the leftover shell with elevated permissions. Do not read the message as a refusal to act.
