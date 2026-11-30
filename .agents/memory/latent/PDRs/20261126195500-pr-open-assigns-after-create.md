---
date: 2026-11-26
keywords: ["pr-open", "assignee", "pull-request", "failure-policy"]
see: ["learnings/20261126200300-devbot-tool-farm-resolves-to-main-checkout.md"]
---

## pr-open assigns after creation, and only the creation is fatal

Stakeholder decision (2026-11-26). `pr-open` takes an optional `--assignee <login>` (`@me` for the caller) and runs three separate calls in order: create the pull request, assign it, then request the Copilot review. Only the creation is fatal. A failed assignee or a review request that does not register is collected and printed as an `ERROR:` line after the JSON report, the pull request keeps its URL, and the process exits 1 so the caller still sees the failure. Assignment is flag-gated rather than unconditional because the `gh-create-pr` plan asks the user whether to assign the pull request, and the command has to be able to carry a "no": the flag is the plan's answer, never a default. The reason it exists at all is that opening a pull request and assigning it were two commands in every session, and the assignee was the step a caller forgot — `--assignee` on `gh pr create` itself is forbidden, because a host that resolves the login before creating aborts the whole creation.
