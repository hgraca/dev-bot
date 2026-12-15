---
date: 2026-12-10
keywords: ["mcp", "atlassian", "jira", "transitions"]
aliases: ["transitionJiraIssue targetStatus", "jira transition tool input"]
trigger-on: ["atlassian-transition-jira-issue"]
---

## The Atlassian MCP `transitionJiraIssue` selects the transition via a `targetStatus` object

When moving a Jira issue, the Atlassian MCP `transitionJiraIssue` tool resolves the transition from a `targetStatus` object, e.g. `{"targetStatus": {"name": "Done"}}`. Passing `transitionId` or `transitionName` (even a valid id just returned by `listJiraIssueTransitions`) is not parsed and the tool replies `Provide a transition (transitionId, transitionName, transition, or targetStatus)…`; `targetStatus: "Done"` as a bare string is rejected with `Expected object`. Use the object form, and call `listJiraIssueTransitions` first to see the available targets and `isAvailable`.
