---
title: JiraBot
description: Works Jira tickets unattended — polls the tickets labelled for it, runs the agent, and talks on the ticket in comments.
skills: ["jirabot-mode"]
commands: ["jirabot-work"]
tools:
  jirabot: Runs one tick, comments on a ticket's run, or cleans up orphaned sessions
---

Unattended work on Jira tickets. A single system crontab line wakes the module; the projects that
opt in declare a `jirabot` block in `.devbot.project.jsonc`.

## What it does

A ticket carrying the `auto-bot` label is worked to an open pull request, with a human answering in
the ticket's comments and merging. A deterministic poll of Jira and GitHub decides what each ticket
needs; when nothing does, no model is invoked.

The dialogue lives on the ticket:

- Questions, approvals and progress are comments on the ticket. `devbot tool jirabot comment "<text>"`
  posts one, tagging the person whose answer is wanted; `--no-mention` is for a checkpoint nobody has
  to answer.
- The comment is posted as the Jira account in the project's connection and signed `authored by
AutoBot`. That signature is how the next tick tells JiraBot's own comments from a human's.
- A question ends the run: there is no session alive to wait in. The next tick sees the human's
  comment and starts a run with it attached.
- Nothing is repeated. A question is asked once; a ticket waiting on an answer shows it in its
  comments.
- The tag is a link, not a notification: the comment is posted as that same Jira account, and Jira
  does not notify an account of its own change. Someone who must be pushed rather than pulled needs a
  separate actor.

Scheduled tasks — the recurring prompts on a cron schedule — are [SlackBot](/modules/agentic/slackbot)'s.
The two modules share a session store and nothing else.

## Configuration

```jsonc
// .devbot.global.jsonc — declare the configuration once, and name it from a project
{
  "jirabot": {
    "gete-jira": {
      "poll_jira": true,
      "poll_github": true,
      "jira_base_url": "https://getinfo.atlassian.net",
      "jira_email": "you@example.com",
      "jira_api_token": "${JIRA_API_TOKEN}",
      "jira_assignees": ["you@example.com"],
    },
  },
}
```

```jsonc
// <project>/.devbot.project.jsonc — name the profile…
{
  "jirabot": "gete-jira"
}

// …or configure this project inline
{
  "jirabot": {
    "poll_jira": false,
    "poll_github": false,
    // All three or none; resolved at tick time from the credentials file.
    "jira_base_url": "https://getinfo.atlassian.net",
    "jira_email": "you@example.com",
    "jira_api_token": "${JIRA_API_TOKEN}",
    // Required. Only pick up tickets assigned to these people; [] picks up nothing.
    "jira_assignees": ["you@example.com"]
  }
}
```

A project is one or the other, never a profile plus overrides. `jira_assignees` is required and `[]`
is a deliberate pause. Every switch defaults to off, and the block is inert until one is enabled.

Every non-default config key is documented in the module's own source: `jirabot/config.ts` rejects
anything it does not understand rather than ignoring it.

## The queue

A ticket is picked up when it carries `auto-bot` and is missing from the terminal labels
(`auto-bot-done`, `auto-bot-abandoned`, `auto-bot-blocked`). Its state lives in the ticket itself, in
`customfield_10877` — a compact record of the owning instance, the project, the opencode session, the
comment and review watermarks, and the phase.

Each tick chooses at most one action per ticket, most urgent first: a merged pull request finishes it
(a comment, `auto-bot-done`, and the assignee restored), a closed one abandons it, a new review or a
new human comment resumes the session, an unstarted ticket starts.

## Talking to the user

Only on the ticket. The agent never holds a Jira credential: the run's environment names the ticket,
and the comment command resolves the connection from the project config at the moment it posts.

## What runs on a schedule

`install.sh` writes one marked block into the user's crontab:

```
* * * * *   jirabot tick      # follow-ups; SlackBot carries the due prompts
17 3 * * *  jirabot cleanup   # orphaned sessions and a vacuum
```

Both entries source `~/.config/devbot/autobot.env` first, because cron has no environment. That file
holds the secrets only; the site and account live in the project config.

Cleanup deletes opencode sessions JiraBot created, once nothing points at them and they are older
than 24 hours — a ticket's state, or a scheduled task's park. It refuses to run while a harness is up
or a ticket could not be read: deleting on partial evidence is the failure it exists to avoid.

## Measuring its load

A tick that completes prints one JSON line — the report plus `metrics`: `duration_ms` (the Bun
process's own uptime to the report), `cpu_user_ms`, `cpu_sys_ms`, `rss_mb`, `jira_calls`,
`agent_runs` and `agent_run_ms`. The CPU and RSS numbers are the tick process's own; the agent run's
CPU and memory are outside them (only its wall time is in `agent_run_ms`). A tick that throws prints
`FATAL:` and no report. Cron appends both to `~/.local/state/devbot/jirabot.log`, so a day of ticks
can be summarised.

`bun run src/agentic/jirabot/tools/jirabot/bench.ts [runs]` runs the real entrypoint (`devbot tool
jirabot tick`) N times (default 20) and prints p50/p95/max of wall, CPU and RSS. It measures the idle
skip path and refuses when jirabot configuration cannot be verified (any project configures an active
`jirabot` block, or a config cannot be read) — pass `--allow-configured` to benchmark a configured
install, whose ticks poll and can start agent runs.

## Limits worth knowing

- Labels record the outcome as well as the trigger; a finished ticket is never re-picked.
- One tick runs at a time (a `mkdir` mutex), so a slow run delays the next minute rather than stacking.
- At most `max_agent_runs_per_tick` agent runs start per tick — the smallest value across the live projects, default 1; the rest wait for the next tick.
- Runs need an OpenCode harness; a `claudecode` project is refused per ticket.
- Follow-ups are at-least-once: the item is recorded before the agent runs and promoted only on
  success, with a three-attempt cap that comments on the ticket instead of looping.
- GitHub polling needs the Jira read anyway — the ticket key is the join.
- **One host at a time.** The instance id in the state is this machine; a state written by another
  instance is treated as dead and handed back.
- **The comment channel is the trust boundary.** Any account that can comment on the ticket can steer
  a run, and the agent runs with `--auto`, so its tool calls are not individually approved.
