---
date: 2026-12-14
keywords: ["git", "fixup", "autosquash", "rebase"]
aliases: ["fixup not folded", "autosquash no-op", "successfully rebased but fixup remains"]
---

## A fixup whose target message was rewritten never folds

`git commit --fixup=<sha>` writes `fixup! <target subject>` — the _subject text_, not only the sha.
If the target's message is later rewritten (a `git reset --soft` plus a re-commit with a corrected
subject), `--autosquash` finds nothing to match: the rebase prints "Successfully rebased and updated"
and leaves the `fixup!` commit standing, so the fixup guard keeps failing and the change looks
lost. Always read the dry-run todo list before squashing (`GIT_SEQUENCE_EDITOR='grep -v "^#" "$1";
false' git rebase -i --autosquash <base>`) and confirm a `fixup` line follows its target. When both
lines say `pick`, reword the fixup with `git commit --amend -m "fixup! <current target subject>"`
and re-run; verify afterwards that `git log --oneline <base>..HEAD` shows no `fixup!` subject.
