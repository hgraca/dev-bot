---
date: 2026-11-30
keywords: ["github-actions", "gh-cli", "job-logs", "logs"]
aliases: ["logs unavailable while running", "escape sequences"]
---

## `gh run view --log` refuses while any job in the run is still going

`gh run view <run> --log` and `--log-failed` both answer `run <id> is still in progress; logs will be available when it is complete` as soon as **any** job in the run is unfinished — even when the job you care about has already failed. In a matrix workflow where `Unit tests` fails in three minutes while `Static: Rector` runs for seven, the failing job's diagnostics are unreachable through `gh run view` for the whole duration, which reads like the logs are missing rather than gated. Go at the job directly instead: `gh run view <run> --json jobs` gives each job's `databaseId`, and `gh api repos/<owner>/<repo>/actions/jobs/<jobId>/logs` returns that job's log immediately. `gh api` refuses it with `the response contains terminal escape sequences; pass --allow-escape-sequences to output it anyway`, so the working form is `gh api --allow-escape-sequences repos/<owner>/<repo>/actions/jobs/<jobId>/logs`, with `sed -e 's/\x1b\[[0-9;]*m//g'` to strip the colour codes before grepping. The same job-scoped API also works once the run completes, so it is a single path for both cases.
