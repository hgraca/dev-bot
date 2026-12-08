---
date: 2026-11-25
keywords: ["shell", "pipefail", "exit-code", "or-operator"]
trigger-on: ["pipeline-fallback", "or-fallback-exit-code"]
---

## `cmd | tail -1 || fallback` never runs the fallback — the pipeline reports `tail`'s status

`a | b || c` takes its exit status from the last command in the pipeline, so a failing first command hidden behind `| tail -1` (or `| head`, `| grep`) looks like success and `c` never runs. Observed while posting a PR comment: `gh pr comment --edit-last | tail -1 || gh pr comment …` silently posted nothing — `--edit-last` failed with no comment to edit, `tail` exited 0, the fallback was skipped, and the only evidence was that the PR's comment count stayed at zero. When a fallback depends on failure, test the status before piping (`if ! gh …; then …; fi`), or set `set -o pipefail` so the pipeline's status reflects the failing command, or capture with `out=$(cmd 2>&1)` and branch on `$?`.
