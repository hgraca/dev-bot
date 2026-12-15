---
date: 2026-12-14
keywords: ["autobot", "jirabot", "slackbot", "module-split", "devbot"]
see: ["PDRs/20261214192000-ticket-dialogue-on-jira-slack-for-tasks.md"]
---

## Split autobot into jirabot, slackbot and a shared core

The `autobot` module carried two unrelated jobs — work Jira tickets, and run scheduled tasks that talk over Slack — under one config block, one tick, one lock and one command. Each could not be installed, scheduled or disabled alone. It is now `src/agentic/jirabot` (tickets: poll, follow-ups, Jira/GitHub edges, `comment`, `cleanup`, the `jirabot-mode` skill and `jirabot-work` command), `src/agentic/slackbot` (scheduled tasks: cron, Slack transport, parks, `say`, `prompts[].name`), and `src/_shared/autobot` (harness binary, lock/mutex, envref, command-body, opencode session CLI, session index, parks reader, project-config walk). Hard cut — no `autobot` config fallback, `modules.autobot` gone, `autobot` block removed; a project declares `jirabot` and/or `slackbot`, inline or naming its own global profile. Two crontab entries and two tick locks replace one. `cleanup` stays in jirabot (it proves a session unreferenced from ticket state plus parks) and reads parks by file rather than importing slackbot's types, keeping the modules uncoupled; a malformed or unreadable park/dir/project makes the reference set incomplete and skips the pass. Tickets with nothing existing to migrate: the 1.17.0/1.18.0 config migrations and their `ensure_autobot_*.py` helpers were deleted. A tool launched through the `.agents/tools` symlink farm resolves relative imports to its real path, so the shared core needs no duplication.
