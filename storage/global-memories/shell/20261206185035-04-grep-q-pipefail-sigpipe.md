---
date: 2026-12-06
keywords: ["shell", "pipefail", "grep", "sigpipe"]
aliases: ["grep -q pipeline failure", "141 exit", "early exit kills the producer"]
trigger-on: ["pipefail-grep-q-sigpipe"]
---

## `producer | grep -q pattern` can report failure on a match under `set -o pipefail`

`grep -q` exits the moment it matches, so the producer that is still writing gets SIGPIPE and dies
with status 141. With `pipefail` the pipeline's status is the rightmost non-zero one — the 141 —
and a successful match reads as a failed command. It bites inside `if`/`elif` conditions of shell
libraries with `set -euo pipefail`, where the branch silently never runs, or runs the wrong way.
The output size decides it: a small producer finishes into the pipe buffer before `grep` exits and
the bug hides; the same code breaks on a larger input.

Feed `grep` a here-string instead of a pipeline — `grep -qE '^BREAKING[ -]CHANGE:' <<<"${body}"` —
or capture the producer's output into a variable first. Never silence it with `|| true`: that
turns a match and a crash into the same answer.
