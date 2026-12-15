---
date: 2026-12-14
keywords: ["shell", "pgrep", "pkill", "process-check"]
aliases: ["pgrep self match", "pkill kills its own shell", "cron bracket trick"]
trigger-on: ["shell-process-check"]
---

## `pgrep -f` matches the wrapper that runs it

`pgrep -f <pattern>` matches every process whose full command line contains `<pattern>` — including the
`sh -c '…'` that a `kubectl exec` (or any wrapper) started to run it, and including a sibling command
line that merely mentions the pattern. A check written as `sh -c 'pgrep -f worker.php && …'` therefore
always reports "running": the wrapper's own argv contains `worker.php`.

The portable fix is the bracket trick: `pgrep -f '[w]orker\.php'` matches the real worker's command
line and not the wrapper's, because the wrapper's argv contains the bracketed text, which the regex
does not match.

Two related traps:

- `pgrep`'s exit 1 for "no match" is indistinguishable from a failed `exec` outside the container. Ask
  the container to answer in a word — `sh -c 'pgrep -f [x]… >/dev/null 2>&1; case $? in 0) echo
running;; 1) echo idle;; *) echo unknown;; esac'` — and treat anything but the two known answers as
  a failure, never as "idle".
- `pkill -P <pid>` is the only portable way to stop a parent's children from a subshell, and the
  binary is not guaranteed in minimal images (busybox usually provides it; `procps` makes it certain).
  Install it where the script runs, guard the call with `command -v`, and never reach for a
  process-group kill (`kill -TERM 0`) — it takes the caller's shell and make with it.
