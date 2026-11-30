---
date: 2026-11-25
keywords: ["finish-flow", "unattended", "improve-reviewing", "wrap-up"]
see: ["ADRs/20261122084931-finish-flow-ends-on-reviewer-improvement.md"]
supersedes: ["ADRs/20261122084931-finish-flow-ends-on-reviewer-improvement.md"]
---

## The finish flow is unattended

Once the finish flow starts it asks nothing: `devbot:remember-session` and `devbot:grade-tools` are silent; `devbot:reconcile-work` keeps an ambiguous item or worktree and reports it instead of asking; and `devbot:improve-reviewing` pushes its branch and opens or updates the standing pull request without a go-ahead. The one go-ahead remains only for a standalone improve-reviewing invocation, outside the flow. Rationale: the human starts the flow deliberately, so a mid-flow prompt defeats it, and the pull request's review is where the reviewer-improvement change is judged. Decided by the project operator on 2026-11-25.
