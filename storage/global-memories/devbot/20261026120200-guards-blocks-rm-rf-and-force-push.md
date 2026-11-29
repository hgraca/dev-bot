---
date: 2026-10-26
keywords: ["devbot", "guards", "rm", "blocked", "hook"]
---

## The guards block `rm -rf` and hand-typed force pushes — both leave the agent's hands

dev-bot's `guards` hook rejects `rm -rf` outright (`[guards] Command blocked: rm -rf is blocked`), the same way it rejects the hand-typed force-push forms its token scan knows: `--force`, `-f` (bundled included), `--force-with-lease`, `--mirror`, a `+refspec`, and those wrapped in a command runner or behind a leading `VAR=value`. Both blocks are intentional and must not be routed around — no alternate recursive-delete tool (`find -delete`, `xargs rm`, a script), no reworded push. Attempting a workaround defeats the guard's core intent.

A force push has one sanctioned route: the `git` module's `git-force-push` tool, which needs
`workspace.allow_force_push: true` and refuses the default branch (see the force-push note). When that
switch is off, or the tool refuses, stop and give the human the exact command plus the reason it is
safe, and let them run it. For `rm -rf` there is no route at all: reaching for another tool to
accomplish the same deletion is the same violation.

Removing a stale linked worktree is normally done with `git worktree remove <path>` + `git worktree prune`, which the guard does **not** block — prefer that over `rm -rf` when the directory is a registered worktree. An orphaned directory (no `.git` file, absent from `git worktree list`) can only be deleted with `rm -rf`, so that one always goes to the human.
