---
date: 2026-12-13
keywords: ["git", "rebase", "autosquash", "sequence-editor"]
trigger-on: ["git-autosquash-squash"]
---

## Piping the sequence editor through `head` can silently drop a fixup

`GIT_SEQUENCE_EDITOR='cat' git rebase -i --autosquash <base> | head -20` looks
like a harmless way to print the plan. The pipe closes early, `cat` dies of
SIGPIPE, git reads the non-zero editor exit as a request to stop, and a rebase is
left in progress with only some commands applied. A later `git rebase --continue`
then commits an empty step, the fixup disappears, and the run still prints
"Successfully rebased".

Print the plan without starting a rebase
(`GIT_SEQUENCE_EDITOR='grep -v "^#" "$1"; false' git rebase -i --autosquash <base>`),
or apply it non-interactively with `GIT_SEQUENCE_EDITOR=:`. Either way verify
afterwards: `git rev-parse HEAD^{tree}` unchanged against the pre-squash tree and
no `fixup!`/`squash!`/`amend!` subject left in the range.
