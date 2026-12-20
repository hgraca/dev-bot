---
date: 2026-12-19
keywords: ["git", "rebase", "autosquash", "fixup", "branch"]
---

## Squash fixups against the old base before rebasing a branch onto a moved default branch

A reviewed feature branch carrying many `fixup!` commits can have its default branch advance underneath it. Do not run `git rebase -i --autosquash origin/<default>` straight onto the new base: autosquash folds each fixup as a patch on its target, and if a fixup touches a file that only a later commit in the branch introduces, the replay conflicts or silently drops hunks (and `-X theirs` can revert lines the target's own fixups added). Instead fold fixups first with `GIT_SEQUENCE_EDITOR=: git rebase -i --autosquash <old-merge-base>`; verify the result's tree equals the pre-rebase tip (`git diff <tip-before> HEAD` empty). Then rebase the clean commit list onto `origin/<default>` and resolve the real conflicts once. After any conflict resolution, diff the final tree against the pre-rebase tip — an autosquash rebase that "succeeded" can still have a hunk flipped; restore the intended file and fix it up into the right commit rather than trusting the exit message.
