---
date: 2026-11-22
keywords: ["finish-flow", "improve-reviewing", "reviewer", "review-loop", "wrap-up"]
see: ["ADRs/20261009111428-finish-flow-work-folder-reconciliation.md"]
supersedes: ["ADRs/20261009111428-finish-flow-work-folder-reconciliation.md"]
superseded_by: ["ADRs/20261125140500-finish-flow-is-unattended.md"]
---

## The finish flow ends on the reviewer improvement step

> **Superseded in part by** `ADRs/20261125140500-finish-flow-is-unattended.md` (2026-11-25) — the one go-ahead to publish no longer applies; the finish flow is unattended.

The primary-agent finish flow gained a fifth, conditional step: after `devbot:reconcile-work`, `devbot:improve-reviewing` turns the findings an external review loop raised on the session's pull request into a pull request against the dev-bot repository that improves `reviewer.md` and `review-implementation/SKILL.md`. It runs only when the session ran an external review loop — Copilot's, a human's, another tool's; our own pre-pull-request `@reviewer` pass is not that loop and does not start it. Three constraints make it work: the change stays generic (a check the reviewer does not perform, never one project's incident, so no project, product, customer or consumer-repository name appears in the instruction or the pull-request body); the pull request is the approval gate, with one go-ahead to publish and none per suggestion; and it writes no memory notes, because the memory capture already ran and stays the last write to the vault. A session with no review loop has no findings and skips the step.
