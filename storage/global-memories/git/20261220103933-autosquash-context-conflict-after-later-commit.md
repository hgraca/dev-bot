---
date: 2026-12-20
keywords: ["git", "autosquash", "fixup", "rebase", "conflict"]
aliases: ["fixup context conflict", "autosquash reorder conflict", "interactive rebase fixup"]
---

## Autosquash conflicts when a fixup was made after a later commit touched adjacent lines

`git rebase -i --autosquash` moves a `fixup!` commit directly after its target. If the fixup was
created after a later commit on the branch had added lines next to the hunk, the fixup's patch
carries that later commit's lines as context; once autosquash places the fixup before that
commit, the context is missing and the rebase stops with a conflict. Resolve by keeping the
target side's content and applying only the fixup's intended change — never paste the later
commit's lines in — then `git rebase --continue`: later commits replay cleanly. Verify the squash
by comparing `git diff <base>...HEAD | git patch-id --stable` with the pre-squash value when the
base moved, or the tree hash when it did not.
