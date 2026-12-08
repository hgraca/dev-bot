---
date: 2026-09-15
keywords: ["git", "autosquash", "fixup", "rebase", "history"]
trigger-on: ["git-history-tidy", "fixup-autosquash"]
---

## Fold "remove then re-add" churn into the commits that introduced it

When a later commit in an unpushed branch re-adds something an earlier commit deleted — the usual shape after a design pivot, where an early step strips code a later step needs again — the final history reads as remove-then-re-add that no reviewer can reconstruct. Fold the corrective delta into the originating commit instead of adding a third commit that cancels it. Stage the inverse of the deletion with `git checkout <target-sha>~1 -- <path>` (materialises that file as it was before the target's change, without touching the rest of the tree), record it with `git commit --fixup=<target-sha>`, and squash it in with `GIT_SEQUENCE_EDITOR=true git rebase -i --autosquash <target-sha>~1` — the env var keeps it non-interactive. Take a safety branch first, and back up any file whose _final_ content you still need, because the rebase only reconstructs the earlier commits' state; re-apply the later work on top of the rewritten history afterwards. Verify the rewrite preserved content by comparing tree hashes before and after: `git rev-parse <old-head>^{tree}` vs `git rev-parse HEAD^{tree}` — identical means every file is byte-identical, so any test result or review taken before the rewrite still holds and must not be re-run. One commit per correction keeps them traceable; never do this on a branch whose commits are already pushed, and check CI for a no-fixup-commits gate that requires the squash.
