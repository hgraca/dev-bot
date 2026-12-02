---
date: 2026-12-02
keywords: ["git", "rebase", "sigpipe", "squash"]
aliases: ["autosquash replay", "reset soft squash"]
trigger-on: ["git-autosquash-fixup", "git-squash-fixups"]
---

## Piping `git rebase -i` to `head` kills it mid-run and leaves a rebase in progress

`GIT_SEQUENCE_EDITOR=cat git rebase -i --autosquash <base> | head -12` looks like a way to show the plan and apply it in one call. It is not: `head` closes the pipe after twelve lines, the rebase takes SIGPIPE, and the repository is left detached with `rebase-merge/` present and only part of the todo applied — resuming re-applies commits onto a half-built state and conflicts. Print the plan with `git log --reverse --format='%h %s' <base>..HEAD`, which touches nothing.

When the fixups need no replay — the squash's only purpose is one commit whose tree equals the tip's — a soft reset is deterministic: `git reset --soft <base> && git commit -C <tip>` keeps the tree, reuses the message, and cannot conflict. Reserve the autosquash replay for when the plan itself must change (reorder, drop, reword). When it does conflict because a fixup touches a file a later commit in the range also changed, see `git/20261202120000-05-autosquash-conflicts-on-multi-commit-files.md`.
