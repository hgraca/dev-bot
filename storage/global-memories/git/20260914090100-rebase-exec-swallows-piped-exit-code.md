---
date: 2026-09-14
keywords: ["git", "rebase", "exec"]
---

## `git rebase --exec 'cmd | tail -N'` never detects failure — the exit code is the last command in the chain

`git rebase --exec '<command>'` only stops the rebase (treating it like a conflict) when `<command>`'s own exit status is non-zero. If `<command>` is a pipe (`make stan | tail -20`) or a `;`-separated chain (`make stan; echo done`), the shell reports the exit code of the LAST stage/command, not the one that actually might have failed — so a failing `make stan` piped through `tail` (which almost always succeeds) silently reports success to `--exec`, and the rebase sails through every commit regardless of real failures. Verified while trying to bisect which commits in a 16-commit range failed PHPStan: `git rebase --exec 'make stan 2>&1 | tail -5'` reported "Successfully rebased" even though several intermediate commits showed `[ERROR] Found 40 errors` in the piped output. Fix: capture the real exit code explicitly and `exit` with it, e.g. `git rebase --exec 'make stan > /tmp/out.txt 2>&1; code=$?; echo "EXIT=$code"; exit $code'` — this correctly stops the rebase at the first commit where the command fails, letting you inspect `/tmp/out.txt` before deciding how to proceed.
