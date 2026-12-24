---
date: 2026-12-24
keywords: ["cronbot", "slackbot", "module-rename", "config-migration"]
aliases: ["slackbot to cronbot", "1.34.0 config migration"]
---

## Rename the slackbot module to cronbot

The scheduled-task module is renamed because cron is what drives it and Slack is only how it reaches
the user; the name now follows the driver and a future transport needs no rename. Identity renamed:
`src/agentic/cronbot` (tool `cronbot tick|say`), config key `cronbot` (project block and global
profiles), module flag `modules.cronbot`, state `<state>/devbot/cronbot/{tick.lock,parks}` and
`<connection>.json`, log `cronbot.log`, crontab marker `# >>> devbot:cronbot >>>`. Slack-named
internals stay (`slack.ts`, `poll_slack`, `slack_user_email`, `slack_bot_token`, `say`), and
`autobot.env` / `DEV_BOT_AUTOBOT_*` are shared with jirabot and untouched. The 1.34.0 config
migration renames the keys and the module flag in place (down reverses them; both refuse a file
carrying both names, and the down half drops the cronbot crontab block and returns the state dir).
`cronbot/install.sh` strips any legacy `devbot:<name>` cron block after a marker-pair preflight that
refuses an unbalanced crontab, and moves or merges the old state dir under both the legacy and target
tick mutexes, rolling back on a failed move or crontab write.
