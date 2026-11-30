---
date: 2026-11-29
keywords: ["github-actions", "run-shell", "pipefail", "grep-q", "silent-pass"]
trigger-on: ["github-actions-run-shell", "ci-guard-silent-pass", "grep-q-command-substitution"]
---

## A `run:` block is `bash -e`, with no `pipefail` — and `grep -q` in `$(…)` empties the variable

On Linux runners the default `run:` shell is `bash --noprofile --norc -e {0}`: **`-e` only**. `pipefail` arrives solely through an explicit `shell: bash`, which is `bash --noprofile --norc -eo pipefail {0}`. Two traps follow, and they pull in opposite directions. A guard written as `if git log … | grep -q '^fixup!'; then` is _safe_ under the default (the pipeline's status is `grep`'s, which is `0`), but once `pipefail` is on — or the repo switches to `shell: bash` — `grep -q` exits at the first match, SIGPIPEs the left-hand command, the pipeline reports `141`, and the `if` never fires: **the guard silently passes on exactly the history it exists to reject**. The second trap is independent of `pipefail` and bites the more common refactor to `offenders="$(git log … | grep -q …)"`: `-q` suppresses the matched lines, so `offenders` is empty whatever the history holds and `[ -n "$offenders" ]` can never fire. Use `grep -E` without `-q`, capture the output, and test the variable — that form is correct under both shells. Verify the shape by extracting the `run:` block and executing it under `bash -e` against a scratch repo with and without the offending commit; a mutation back to `grep -q` must make the test fail, or the test proves nothing.
