---
date: 2026-12-08
keywords: ["shell", "pipefail", "grep"]
trigger-on: ["shell-pipefail-grep-q", "set-euo-pipefail"]
---

## `grep -q` in a pipeline under `set -o pipefail` reports a match as a failure

`printf '%s\n' "$list" | grep -qE 'pattern'` under `set -euo pipefail` can take the whole pipeline down with status 141: `grep -q` exits at the first match, the producer then writes into a closed pipe and dies of SIGPIPE, and `pipefail` surfaces that 141 instead of grep's 0. An `if` around it then reads a *successful* match as "no match" — silently dropping whatever the branch guarded.

It only bites when the producer writes more than the pipe buffer holds, so it survives small-input testing and fails later on real data.

Fix: remove the pipe. `grep -qE 'pattern' <<<"$list"` uses a herestring (a temp file), so there is no producer to signal. Same medicine for `command | grep -q` on any output of unknown size.

Related trap in the same family: `cmd && var=value` as a bare statement under `set -e` — the failing `cmd` is not exempt, so the script exits instead of continuing; write it as an `if`.
