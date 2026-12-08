---
date: 2026-09-18
keywords: ["git", "rebase", "autosquash", "fixup"]
trigger-on: ["git-autosquash", "git-fixup-squash"]
---

## An inline `GIT_SEQUENCE_EDITOR` no-op silently fails — use a script file

Git invokes the sequence editor as `<editor> <todo-path>`: it **appends** the path to whatever the setting expands to. An inline shell snippet that references `$1` — e.g. `GIT_SEQUENCE_EDITOR='cp "$1" /tmp/x'` — therefore gets an empty `$1` and the todo path appended as a further argument (`cp: ...git-rebase-todo: Not a directory`), and the rebase aborts mid-flight (`git status` then reports "You are currently editing a commit while rebasing"; `git rebase --abort` recovers). Only a real executable file receives the path as `$1`.

Reliable non-interactive autosquash once the plan has been reviewed:

```sh
printf '#!/bin/sh\nexit 0\n' > /tmp/seqed.sh && chmod +x /tmp/seqed.sh
GIT_SEQUENCE_EDITOR=/tmp/seqed.sh git rebase -i --autosquash <base>
```

Because `git` prefers `GIT_SEQUENCE_EDITOR` over any configured editor, this also sidesteps tools that would otherwise open an editor for the todo. Verify the rewrite preserved content by capturing `git rev-parse HEAD^{tree}` before and after — folding fixups must leave the tree byte-identical.
