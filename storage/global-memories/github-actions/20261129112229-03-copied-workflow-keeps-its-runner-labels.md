---
date: 2026-11-29
keywords: ["github-actions", "runs-on", "self-hosted", "workflow-copy"]
trigger-on: ["github-actions-runs-on-label", "copied-workflow-runners", "job-queued-forever"]
aliases: ["runs-on self-hosted labels", "workflow never starts"]
---

## A workflow copied from another repo keeps its runner labels and queues forever

Workflows travel as files but runners do not. A job written for RunsOn carries `runs-on: runs-on=${{ github.run_id }}/runner=1cpu-linux-x64` plus a `uses: runs-on/action@v2` step, and copying it into a repo with no RunsOn app subscribed produces a job that sits in **Queued** with no message explaining why — nothing is red, nothing is fast, the check simply never reports. Before copying any workflow between repos, read every `runs-on:` and every `uses:` and confirm the receiving repo has the runner or the marketplace app behind it; for a plain GitHub-hosted target, replace the label with `ubuntu-latest` and drop the runner-setup step. The same review covers `permissions:` — a copy that omits it inherits the repo default, so add the narrowest block (`contents: read`) explicitly rather than relying on it.
