---
date: 2026-11-29
keywords: ["mcp", "atlassian", "jira", "editJiraIssue", "transitions"]
aliases: ["Provide at least one field to edit", "listJiraIssueTransitions", "set a Jira description"]
---

## The Atlassian MCP's `editJiraIssue` takes `fields`, not top-level field names

`editJiraIssue({ cloudId, issueIdOrKey, description })` fails with "Provide at least one field to
edit, or rankBeforeIssue / rankAfterIssue to reorder the issue on a board" — the tool's description
says every field is set, but the arguments must be nested: `fields: { description: "…" }`. Nothing in
the error names the shape, so the natural first attempt reads like a missing field rather than a
missing wrapper. Same surface, second trap: `getTransitionsForJiraIssue` is not a tool. Listing
transitions is `listJiraIssueTransitions`, reached through `discover` (or the `executeRead` family)
rather than the primary tool list — when an Atlassian tool name is not there, `discover` is the lookup,
never a guess at a neighbouring name.
