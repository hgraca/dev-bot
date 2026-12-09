---
name: review-make
description: "Review checks: Read when the diff touches a Makefile."
---

# Make

Read when the diff touches a Makefile.

Numbered 1..1 within this file.

1. **Prerequisites are unordered under `make -j`** — when a target lists several prerequisites and one of them guards, checks or produces something the others depend on:

- Enumerate the prerequisites and ask which must run **first**. Make imposes no order among siblings, so `target: guard migrate` may run `migrate` before `guard` as soon as parallelism is on, and the guard that loses the race permits exactly what it exists to prevent.
- Require the ordering to be explicit: the guarded step invoked from the target's recipe after the guard, or the guard made a prerequisite of the guarded step itself. For every path that reaches the step, say why it still cannot bypass the guard.
- Check that the guard is listed in `.PHONY`: a non-phony target is skipped whenever a file or directory of its name exists, so the check silently stops running. The same holds for any target whose only purpose is an action.
- WARNING; BLOCKER when the unguarded step migrates, deploys or is otherwise irreversible.
