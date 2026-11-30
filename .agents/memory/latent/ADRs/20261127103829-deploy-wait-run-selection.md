---
date: 2026-11-27
keywords: ["deploy-wait", "github-actions", "run-selection", "baseline"]
aliases: ["wait for a deployment", "stale deploy run"]
---

## deploy-wait waits on a run pinned by commit and newer than the baseline

`deploy-wait` treats a deployment as a GitHub Actions workflow run, because the app deploys are
`workflow_dispatch` workflows that build images and push to the GitOps repository, while GitHub's
Deployments API carries only `github-pages` records on GET-E repos. Without an explicit run id it
requires `--branch` or `--commit`: the branch tip is resolved once with `gh api
repos/<repo>/commits/<branch> --jq .sha`, a commit prefix is expanded to a full SHA, and the selected
run is the newest one for that commit whose id is above the baseline captured at the call. The run-id
baseline replaces any clock comparison, so a rerun waits for its own run even when the previous
deployment of the same commit already completed, and a stale queued or in-progress run is never
adopted; `--last` is the explicit opt-in to read an existing run's verdict. Every `gh` call is clamped
to the time left in `--timeout`, and a call cut off by the deadline exits 4 rather than 1.
