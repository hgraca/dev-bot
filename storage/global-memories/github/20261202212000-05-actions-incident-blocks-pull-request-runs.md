---
date: 2026-12-02
keywords: ["github", "actions", "pull-request", "workflow-dispatch", "outage"]
trigger-on: ["github-actions-required-checks-stuck"]
---

## When Actions is degraded, `pull_request` runs are not created at all

The symptom reads like a branch problem: required checks sit "expected" forever, `gh pr checks` reports "no checks reported on the branch", and the run history has no entry for the head — while other workflows (Copilot, Jekyll) still fire, because they are triggered on different event paths. A rebase makes it look self-inflicted by handing the PR a fresh SHA that nothing ever ran on, so first check `githubstatus.com` for an open Actions or Webhooks incident before touching the branch.

`gh workflow run <workflow> --ref <branch>` is the workaround: it runs the same jobs and leaves green check-runs on the head commit. Two limits make that evidence weaker than a real `pull_request` run. The dispatched suites do not populate the PR's `statusCheckRollup`, so the UI still shows nothing even though the commit is green; and during an outage a job can be force-completed as `success` with its test step left `in_progress` and no conclusion, which the repo's `test` gate job accepts because a skipped job reports success — read the job's steps, not just its conclusion, before treating a green run as proof.
