---
date: 2026-12-14
keywords: ["jirabot", "slackbot", "auto-bot", "ticket-comments", "slack"]
see: ["ADRs/20261214192000-autobot-split-jirabot-slackbot.md"]
---

## Ticket dialogue on the ticket; Slack for scheduled tasks only

Stakeholder rule (2026-12-14): every interaction on a Jira ticket happens as a comment on that ticket — refinement questions, approvals, checkpoints, hand-back. The hourly "still waiting" reminder was dropped entirely; instead the comment that asks tags the person whose answer is wanted (`[~accountid:…]`, wiki markup in the REST v2 string body). The tag is a link and does not notify, because the comment is posted as that same Jira account and Jira does not notify an account of its own change — accepted, since a second seat was not wanted; a push-style alert would need a separate actor. Slack is reserved for recurring `prompts` tasks, which have no ticket. Entry stays the `auto-bot` label; a comment on a state-less ticket is still ignored. Enforced in code, not only in the skill text: a ticket in the run environment is refused by `say`, and `--ask` requires a task.
