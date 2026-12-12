---
title: AutoBot
description: Scheduled agent prompts, deterministic follow-up polling for Jira and GitHub, ticket work answered on the ticket, and Slack for the scheduled runs.
skills: ["autobot-mode"]
commands: ["autobot-work"]
tools:
  autobot: Runs one tick, posts a comment on a ticket's run, or sends a scheduled task's Slack message
---

Scheduled agent work for the projects a devbot harness is running in. A single system crontab line
wakes the module; every project declares its own prompts in `.devbot.project.jsonc` under `autobot`.

## What it does

Two independent halves, in this order:

1. **Follow-ups** — a deterministic poll of Jira and GitHub. It compares what a human did against the
   stored watermark and produces a list of actions. When there is nothing to do, the list is empty
   and no model is invoked.
2. **Scheduled tasks** — per-project `{schedule, prompt, name?}` entries that are due at this tick,
   serialised, one lock per tick.

A ticket carrying the `auto-bot` label is worked to an open pull request, with a human answering
questions in Jira and merging. The `[repo]` prefix pins the checkout; without one, the session starts
at the workspace root and resolves the owning project itself. Every comment AutoBot writes ends with `authored by AutoBot` — that
signature is how it tells its own replies from a human's, so no separate bot identity is needed. Each ticket carries its session in the `Autobot session` field
(`customfield_10877`), so a continuation resumes the same opencode session rather than starting over.

## Configuration

A project either names a profile declared once in the global config, or configures itself inline. A
project is one or the other — there are no profile-plus-overrides.

```jsonc
// .devbot.global.jsonc — declare the configuration once
{
  "autobot": {
    "gete-jira": {
      "poll_jira": true,
      "poll_github": true,
      "jira_base_url": "https://getinfo.atlassian.net",
      "jira_email": "you@example.com",
      "jira_api_token": "${JIRA_API_TOKEN}",
      "jira_assignees": ["you@example.com"],
      "poll_slack": true,
      "slack_user_email": "you@example.com",
      "slack_bot_token": "${SLACK_BOT_TOKEN}",
      "prompts": []
    }
  }
}

// <project>/.devbot.project.jsonc — name it…
{
  "autobot": "gete-jira"
}

// …or configure this project inline
{
  "autobot": {
    "poll_jira": false, // deterministic Jira follow-up poll
    "poll_github": false, // deterministic GitHub follow-up poll
    "jira_base_url": "https://getinfo.atlassian.net",
    "jira_email": "you@example.com",
    // this is needed in the cron job: set JIRA_API_TOKEN in ~/.config/devbot/autobot.env
    // (export JIRA_API_TOKEN=paste-the-token-here) or put the token directly here
    "jira_api_token": "${JIRA_API_TOKEN}",
    // Required. Only pick up tickets assigned to these people; [] picks up nothing.
    "jira_assignees": ["you@example.com"],
    // Slack, for the scheduled tasks only. Both or neither; both when poll_slack is on.
    "poll_slack": false,
    "slack_user_email": "you@example.com",
    "slack_bot_token": "${SLACK_BOT_TOKEN}",
    "prompts": [
      // { "schedule": "*/5 * * * *", "prompt": "Work ARC-1017 to an open pull request." }
      // "name" is optional: it is the Slack thread's key, so a named prompt keeps one thread.
      // { "name": "daily-triage", "schedule": "0 9 * * 1-5", "prompt": "Triage the queue." }
    ]
  }
}
```

A scheduled `prompt` is sent to the agent as plain text, not as a slash command: a 2.x host does not
dispatch one from a non-interactive run. The runs AutoBot starts itself work the same way — the prompt
is the `autobot-work` command's own body with the ticket substituted, so the instructions reach the
agent whatever the project's harness is.

Every switch defaults to off, and the block is inert until one is enabled. A project is skipped unless
a devbot harness is running there — the watch is the one lock file per PID the harness start script
writes under `<devbot_dir>/state/devbot/`.

`jira_assignees` is required and narrows the pickup to tickets assigned to those people. `[]` means
pick up nothing — a deliberate pause that keeps the labels in place — so a project always says which
it wants rather than inheriting a default by omission. Projects sharing a connection union their lists,
and the filter never applies to cleanup, which reads state rather than selecting work.

Each instance is independent: projects are grouped by the connection they configure, each group is
polled with its own connection, and a ticket is answered with the connection of the project that owns
it. Two projects pointing at different Jira sites is a normal setup, not an error. The token may be a
literal, in which case it lives in this file — or `${VAR}` (devbot's canonical form is `{env:VAR}`),
resolved at tick time from the environment the cron entry sources.

## Talking to the user

Two channels, and the split is by what is being worked on rather than by preference.

### On the ticket (Jira comments)

A ticket run talks on the ticket, and only there. Everything it tells the user, and everything it asks,
is a comment:

```bash
devbot tool autobot comment "<message>"                # a question: tags the person whose answer is wanted
devbot tool autobot comment --no-mention "<message>"   # a checkpoint: nobody has to answer
```

- The comment is posted as the Jira account in the project's connection and signed `authored by
AutoBot`. The signature is how the next tick tells it from a human's, so a question is never read
  back as its own answer.
- A question ends the run: there is no session alive to wait in. The next tick sees the human's
  comment and starts a run with it attached — the same path a follow-up comment takes.
- Which issue is being worked comes from the run's environment, which the executor sets; the agent
  never handles a Jira credential or an account id.
- Nothing is repeated. A question asked once is not asked again: a ticket waiting on an answer shows
  it in its comments, and the requester was tagged when it was asked. The tag is a link in the
  comment, not a notification: the comment is posted as that same Jira account, and Jira does not
  notify an account of its own change. Someone who must be pushed rather than pulled needs a
  separate actor. A mention whose account cannot be resolved is stored by Jira as `unknown`.

The comments are team-visible. That is the point — the reasoning behind the work sits with the work —
but it is also why checkpoints are one or two lines and why a question is asked alone, without a
preamble.

### For scheduled tasks (Slack)

A `prompts` entry is not a ticket: it runs on its own schedule, has no issue to comment on, and talks
to one person over Slack.

- `slack_user_email` names the one person the bot talks to, and `users.lookupByEmail` turns it into an
  id — so the configuration carries an address, not a Slack id. The app needs `chat:write`,
  `im:history`, `im:read` and `users:read.email`.
- Only that person's replies count. Anyone else in the workspace is ignored, and the bot's own
  messages carry no author, so it cannot answer itself.
- Each **task** gets one thread, keyed by the prompt's `name` — or, when it has none, by a hash of its
  text. An unnamed prompt whose text is edited opens a new thread; name it to keep the thread.
- A question from a task parks: `devbot tool autobot say --ask --phase <phase> "<question>"` posts it and
  writes the park record. The run then ends; the next tick reads the reply, starts a fresh run with
  the question and the answer attached, and clears the park. Phases: `refining`, `awaiting_restate`,
  `awaiting_plan`. A bare reply in the direct message addresses the only parked question; with
  several open, reply in the question's thread.
- `devbot tool autobot say "<message>"` without `--ask` is a plain progress report. A run working a
  ticket cannot use it at all — that is a refusal, not a convention.
- A task waiting on an answer is not started again by its schedule. Its next run would write the same
  park, and the reply would resume whichever run happened to be there.

### Setting up the Slack app

Only needed for scheduled tasks. The app is created once per workspace, by hand — nothing here is
scripted.

1. At <https://api.slack.com/apps>, choose _Create New App → From scratch_, name it, and pick the
   workspace.
2. Under _OAuth & Permissions_, add exactly four bot token scopes: `chat:write`, `im:history`,
   `im:read` and `users:read.email`. No event subscriptions, no Socket Mode, no redirect URL — the
   tick polls, it never listens.
3. _Install to Workspace_, approve, and copy the _Bot User OAuth Token_ (`xoxb-…`).
4. Leave it unpublished: never submit it to the workspace directory. Slack has no per-member app
   visibility, so that is the whole restriction — nobody finds the app in the directory, the bot DMs
   only `slack_user_email`, and every other sender is ignored. True per-member visibility needs
   Enterprise Grid controls.
5. Store the token in the credentials file, beside the Jira token, and keep that file `0600`:

   ```bash
   chmod 600 ~/.config/devbot/autobot.env
   # ~/.config/devbot/autobot.env
   export SLACK_BOT_TOKEN=xoxb-…
   ```

   `install.sh` refuses to register the cron entry against a file that is not `0600`: cron sources it
   as shell code and it holds the tokens.

6. Enable it in the project: `"poll_slack": true`, `"slack_user_email": "<the one person>"`, and
   `"slack_bot_token": "${SLACK_BOT_TOKEN}"`. Enabling `poll_slack` without the pair is a hard
   configuration error; `${VAR}` (the canonical form is `{env:VAR}`) resolves at tick time from the
   file above.

7. Check the wiring from the project directory before trusting a task to it:

   ```bash
   devbot tool autobot say --ticket ARC-1019 "hello"
   ```

   It posts into the direct message and fails loudly when either key is missing. `poll_slack` is what
   makes the tick read the reply. The `--ticket` is the hand check only: inside a run, `say` refuses a
   ticket outright and points at `autobot comment`, so a ticket conversation cannot drift back onto
   Slack.

## What runs on a schedule

`install.sh` writes one marked block into the user's crontab:

```
* * * * *   autobot tick      # follow-ups, then any prompts that are due
17 3 * * *  autobot cleanup   # orphaned sessions and a vacuum
```

The entry sources `${XDG_CONFIG_HOME:-~/.config}/devbot/autobot.env` first, because cron has no
environment. That file provides:

```bash
export JIRA_API_TOKEN=…
export SLACK_BOT_TOKEN=xoxb-… # only when poll_slack is on
```

That file holds the secret only. `jira_base_url` and `jira_email` live in the project config, and there
is no bot account: the label is the trigger, and the signature on every comment is what keeps AutoBot
from answering itself.

`DEV_BOT_AUTOBOT=off` skips registration; installing as root is refused, because root's crontab has
none of the user's opencode store, `gh` login or checkouts.

## Limits worth knowing

- Labels record the outcome as well as the trigger: `auto-bot` in the queue, then `auto-bot-done`,
  `auto-bot-abandoned` or `auto-bot-blocked`. The ticket is never re-picked.
- One tick runs at a time (a `mkdir` mutex), so a slow run delays the next minute rather than stacking.
- Runs need an OpenCode harness — `opencode` or `opencode-v2`, whose binary and session store are
  resolved per project. A `claudecode` project is refused per ticket: AutoBot's run, list and delete
  path is OpenCode's CLI.
- Follow-ups are at-least-once: the item is recorded before the agent runs and promoted only on
  success, with a three-attempt cap that comments on the ticket instead of looping.
- GitHub polling needs the Jira read anyway — the ticket key is the join.
- Deleting a session does not shrink `opencode.db`, which is why cleanup follows with a vacuum where
  the host exposes one — v1 does; a 2.x host owns its store, so cleanup there only deletes. A session
  named by a ticket's state **or** by a task's park is never deleted: either is a record of work a
  reply can still resume.
- **One host at a time.** The instance id in the state is this machine; a state written by another
  instance is treated as dead and handed back. Two hosts must not run the tick against the same bot
  account until instance liveness is shared.
- **The comment channel is the trust boundary.** Any account that can comment on the ticket can steer
  a run, and the agent runs with `--auto`, so its tool calls are not individually approved. Keep the
  bot out of projects where untrusted users can comment.
