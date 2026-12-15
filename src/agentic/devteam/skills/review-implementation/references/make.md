---
name: review-make
description: "Review checks: Read when the diff touches a Makefile."
---

# Make

Read when the diff touches a Makefile.

Numbered 1..3 within this file.

1. **Prerequisites are unordered under `make -j`** — when a target lists several prerequisites and one of them guards, checks or produces something the others depend on:

- Enumerate the prerequisites and ask which must run **first**. Make imposes no order among siblings, so `target: guard migrate` may run `migrate` before `guard` as soon as parallelism is on, and the guard that loses the race permits exactly what it exists to prevent.
- Require the ordering to be explicit: the guarded step invoked from the target's recipe after the guard, or the guard made a prerequisite of the guarded step itself. For every path that reaches the step, say why it still cannot bypass the guard.
- Check that the guard is listed in `.PHONY`: a non-phony target is skipped whenever a file or directory of its name exists, so the check silently stops running. The same holds for any target whose only purpose is an action.
- WARNING; BLOCKER when the unguarded step migrates, deploys or is otherwise irreversible.

2. **A command-line variable is data the makefile must not re-expand** — when a makefile validates or forwards a variable the caller can set (`make VAR=…`), especially one interpolated into a shell command:

- A command-line variable is recursively expanded and automatically exported, and a makefile assignment to it is ignored unless prefixed with `override`. The recursive value is expanded when Make builds a child environment (a recipe, `$(shell …)`), so an embedded `$(shell …)` runs even when the value is only being validated.
- Read the raw value with `$(value VAR)`, not `$(VAR)`: expanding a simple variable that holds raw text rescans and executes it. Materialise it with `override VAR := $(value VAR)` and export that, then reject anything that still carries `$` or an unescaped quote as data.
- When the value is interpolated into a shell command, quote it for that shell (a single-quoted string with `'` escaped) and reject a value outside the grammar; never rely on the shell to neutralise a `$(…)` that Make already expanded once.
- WARNING; BLOCKER when the value is caller- or environment-influenced and the command is privileged or destructive.

3. **Every action target the diff adds is listed as phony** — when a makefile gains a target whose recipe performs an action rather than producing a file (a test entry point, a deploy step, a wrapper around a script):

- Verify the target is covered by the makefile's phony mechanism — `.PHONY` directly, or the variable the makefile expands into it. A target missing from that list is silently skipped whenever a file or directory of the same name exists in the checkout, and nothing reports it: `make` prints "up to date" and exits 0.
- Read the mechanism, not the spelling: a list that feeds `.PHONY` through a variable covers only the names that variable holds, so a target added beside the list, or a variable left out of the `.PHONY` line, is not phony. Prove it — create a same-named file and confirm the recipe still runs.
- WARNING; BLOCKER when the target gates a merge, a release or any check that is expected to run.
