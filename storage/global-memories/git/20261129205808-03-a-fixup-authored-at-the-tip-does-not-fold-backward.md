---
date: 2026-11-29
keywords: ["git", "fixup", "autosquash", "rebase", "review"]
aliases: ["fixup conflicts", "squash backwards", "address review"]
---

## A fixup made at the tip usually will not fold backward

`git commit --fixup <target>` records a diff against the **tip**, not against its target. When commits made after the target touch the same lines — which is the normal case for a review loop, where later commits also edit the file being corrected — `git rebase -i --autosquash` stops with a conflict at the fixup. Neither side is right: taking the fixup's side drags the later commits' changes backwards, and taking the target's side drops the correction.

The invariant that makes this tractable is **the tree must not change**. If the final tree is already reviewed, any conflict can be resolved to the tip's content for that file and the branch still ends where it was. When several fixups target different commits and the conflicts become frequent, the cheaper shape is to reorder every `fixup!` line to the end of the todo list and squash them together into one commit — reordering alone cannot conflict — then note in that commit's body what it carries, since its subject no longer describes it. Check `git diff --stat <tip> HEAD` is empty afterwards; that is the whole proof.
