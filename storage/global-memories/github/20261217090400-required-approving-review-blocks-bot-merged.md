---
date: 2026-12-17
keywords: ["github", "branch-protection", "review", "copilot", "pr"]
trigger-on: ["pr-review-required", "copilot-review"]
---

## A required approving review is not satisfied by a Copilot COMMENTED review

When a repository's branch protection requires an approving review, a pull request whose required checks are all green and which is `MERGEABLE` still reports `reviewDecision: REVIEW_REQUIRED` and `mergeStateStatus: BLOCKED` if the only review is Copilot's — Copilot leaves `COMMENTED` (or `APPROVED` only when it finds nothing to comment on), and `gh-pr-watch --until green` still answers 6 because approval is the human's gate. Check `reviewDecision` when a PR that looks green cannot be merged; a bot cannot approve its own or another author's PR, so the merge waits on a human approval.
