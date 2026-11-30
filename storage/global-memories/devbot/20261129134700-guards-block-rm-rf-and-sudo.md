---
date: 2026-11-29
keywords: ["devbot", "guards", "sudo", "rm-rf", "handover"]
aliases: ["root-owned sweep is a human handover", "guards block the documented remedy"]
trigger-on: ["devbot-worktree-cleanup", "worktree-remove"]
---

## The guards deny `rm -rf` and `sudo`, so a root-owned sweep is always a handover

The shipped guard rules in both `.devbot.project.jsonc` and `.devbot.global.jsonc` deny `rm -rf` and `sudo .*`, which is exactly the pair a root-owned worktree cleanup needs: the documented remedy — `sudo find <dir> -depth -delete`, prescribed by the worktree-cleanup memory — is blocked twice over, so an agent that reaches for it fails and an agent that substitutes `find -delete` or `-exec rm` is routing around the rule rather than solving the problem. Treat the sweep as a handover: hand the exact `sudo` commands to the human in the chat and in the work item's plan, record who runs them, and verify the directories are gone before closing the item (`find <dir> -user root | wc -l`, or existence of the directory itself) — an item whose only residue is a privileged delete stays in `active/` until that verification, because nothing else in the vault will track it once it is archived. Same rule for anything else the guards deny: a blocked command is a decision point for the human, never a parsing problem to work around.
