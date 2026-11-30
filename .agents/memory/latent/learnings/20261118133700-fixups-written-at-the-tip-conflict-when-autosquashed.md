---
date: 2026-11-18
keywords: ["git", "fixup", "autosquash", "rebase"]
see: ["learnings/20261111103000-autosquash-theirs-strategy-rewrites-content.md"]
---

# A fixup written at the tip conflicts when autosquashed into an earlier target

`git commit --fixup! <target>` records only a subject; the _diff_ is whatever the working tree has
against the current HEAD, which is the tip. When the fixup touches a region another commit added
after the target, `rebase -i --autosquash` moves that hunk next to the target, where the surrounding
context does not exist yet — the rebase stops with a conflict on a change that was never in doubt.
Nine such fixups on one branch produced a conflict whose "theirs" side carried a whole function added
by a later commit.

Author the fixup against the target's state when the change is not independent: check out the target,
apply the edit there, commit as `fixup!`, then `git rebase --onto <new-target> <old-target> <branch>`
to replay the rest — that is how the earlier recovery edits were landed cleanly. When the fixups are
already at the tip, expect conflicts and resolve per file by keeping the pre-squash tree (see the
`-X theirs` note: that strategy silently drops base content).
