---
date: 2026-11-23
keywords: ["atlassian", "jira", "assignee", "editJiraIssue"]
trigger-on: ["jira-issue-assignment"]
---

## Passing an assignee in `fields` is silently dropped

`editJiraIssue` accepts both `fields` and `additional_fields`, and they are not interchangeable. An `assignee` placed in `fields` is dropped without an error — the call returns success and the issue stays unassigned — while the same value in `additional_fields` applies. The failure mode is the bad one: no exception, so a loop over twenty issues reports twenty successes and changes nothing. Verify by reading the issue back, and reach for `additional_fields` for `assignee` specifically; ordinary fields such as summary, labels and description work in `fields`. Also confirm the account is actually assignable in that project (`listJiraIssueAssignableUsers`), because an account id from another site or a non-member is accepted by the call and still never lands.
