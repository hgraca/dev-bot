---
title: SlackBot
description: Runs scheduled agent tasks unattended and talks to one person over Slack — the recurring half of AutoBot.
tools:
  slackbot: Runs one tick, or messages the user about a scheduled task
---

Recurring agent work with nobody at a terminal. A single system crontab line wakes the module; the
projects that opt in declare a `slackbot` block in `.devbot.project.jsonc`.

## What it does

A `prompts` entry is a task: text and a five-field cron schedule. When it is due, SlackBot starts an
agent session in the project's checkout and lets it run. The task has no ticket — it talks to its
user over a Slack direct message, and anything the user answers comes back the same way one tick
later.

- `slack_user_email` names the one person the bot talks to, and `users.lookupByEmail` turns it into an
  id — the configuration carries an address, not a Slack id.
- Only that person's replies count. Anyone else in the workspace is ignored, and the bot's own
  messages carry no author, so it cannot answer itself.
- Each task gets one thread, keyed by its `name` — or, when it has none, by a hash of its text. An
  unnamed prompt whose text is edited opens a new thread; name it to keep the thread.
- A task waiting on an answer is not started again by its schedule: its next run would overwrite the
  question the reply is going to answer.

Ticket work is [JiraBot](/modules/agentic/jirabot)'s, and it talks on the ticket. The two modules
share a session store and nothing else.

## Configuration

```jsonc
// .devbot.global.jsonc — declare the configuration once, and name it from a project
{
  "slackbot": {
    "<ORG>-slack": {
      "poll_slack": true,
      "slack_user_email": "you@example.com",
      "slack_bot_token": "${SLACK_BOT_TOKEN}",
      "prompts": [
        {
          "name": "daily-triage",
          "schedule": "0 9 * * 1-5",
          "prompt": "Triage the queue.",
        },
      ],
    },
  },
}
```

```jsonc
// <project>/.devbot.project.jsonc — name the profile…
{
  "slackbot": "<ORG>-slack"
}

// …or configure this project inline
{
  "slackbot": {
    // Read the direct message for replies. Needs the pair below.
    "poll_slack": true,
    // Both or neither.
    "slack_user_email": "you@example.com",
    "slack_bot_token": "${SLACK_BOT_TOKEN}",
    "prompts": [
      // `name` is optional: it keys the task's Slack thread, so a named task keeps one thread.
      { "schedule": "0 9 * * *", "prompt": "Summarise yesterday's alerts." }
    ]
  }
}
```

A prompt id must be unique across a project, whether it came from a `name` or a hash of the text: two
entries sharing one would share a thread and a park.

## Talking to the user

```bash
devbot tool slackbot say "<message>"                                   # a progress report
devbot tool slackbot say --ask --phase <phase> "<question>"            # a question, parked
```

`--ask` writes a park record beside the conversation: the question, its thread, and the session that
asked it. The run then ends; the next tick reads the reply, starts a run with the question and the
answer attached, and clears the park. Phases: `refining`, `awaiting_restate`, `awaiting_plan`.

A reply inside a thread addresses that thread's task. A bare message in the direct message addresses
the only parked task — with several open, reply in the question's thread.

The token is resolved by the command, so it never enters the agent's context: set `SLACK_BOT_TOKEN`
in `~/.config/devbot/autobot.env`.

### Setting up the app

The app is created once per workspace, by hand — nothing here is scripted.

1. At <https://api.slack.com/apps>, choose _Create New App → From scratch_, name it, and pick the
   workspace.
2. Under _OAuth & Permissions_, add exactly four bot token scopes: `chat:write`, `im:history`,
   `im:read` and `users:read.email`. No event subscriptions, no Socket Mode, no redirect URL — the
   tick polls, it never listens.
3. _Install to Workspace_, approve, and copy the _Bot User OAuth Token_ (`xoxb-…`).
4. Leave it unpublished: nobody finds it in the directory, the bot DMs only `slack_user_email`, and
   every other sender is ignored.
5. Store the token in the credentials file beside the Jira token, and keep that file `0600`:

   ```bash
   chmod 600 ~/.config/devbot/autobot.env
   export SLACK_BOT_TOKEN=xoxb-…
   ```

6. Enabling `poll_slack` without the user/token pair is a hard configuration error.
7. Check the wiring from the project directory before trusting a task to it — `say` refuses a run
   that is not a task, so a bare shell needs a task identity:

   ```bash
   DEV_BOT_AUTOBOT_PROMPT=check devbot tool slackbot say "hello"
   ```

## What runs on a schedule

`install.sh` writes one marked block into the user's crontab:

```
* * * * *   slackbot tick      # replies, then any task that is due
```

Housekeeping is JiraBot's: only its pass can prove a session unreferenced across both modules.
