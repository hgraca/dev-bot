---
date: 2026-12-11
keywords: ["devbot", "atlassian", "jira", "transition", "mcp"]
trigger-on: ["jira-transition-fails", "atlassian-tool-arguments"]
---

## The Jira transition tool rejects every argument shape — drive it through executeWrite

`transitionJiraIssue` fails with `Provide a transition (transitionId, transitionName, transition, or assign target)` no matter which of those arguments is supplied, including a `transitionId` taken verbatim from the issue's own transitions. The same operation succeeds through the generic write runner: discover it first (`discover` → `listJiraIssueTransitions` returns the ids and the status each leads to, matching a status rather than a transition name), then `executeWrite({ name: "transitionJiraIssue", cloudId, inputs: { issueIdOrKey, transitionId } })`. Reads are unaffected — `executeRead` with `listJiraIssueTransitions` lists the valid moves for the calling user. Use the discovered id, never a guessed status name: the transition name and the target status are separate fields, and a workflow commonly has a transition called something else entirely.
