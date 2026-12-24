---
date: 2026-12-24
keywords: ["make-test", "bats", "timeout", "opencode", "shell"]
aliases:
  [
    "background shell killed at 600s",
    "make test times out",
    "tail hides test progress",
  ]
---

# The full suite now runs past the 600 s background-shell cap

On 2026-12-24 the full `make test` in a fresh worktree held 5 642 BATS tests and ran for roughly
twelve minutes on this box — over the 600 s default bound a background shell applies when no
`timeout` is passed, which killed the run (exit 143) with no visible progress because the command
ended in `| tail -40` (the pipe buffers until the process exits). Run the gate untruncated and with
an explicit long timeout when driving it from an agent (`background: true` plus a
`timeout` around 40 minutes), or read the streamed output file for progress. The older
"`make test` takes ~90 s" figure predates the test count growing several-fold; treat the wall clock
as contention-bound and measure before budgeting.
