---
date: 2026-12-11
keywords: ["github", "dependabot", "cronjob", "schedule"]
aliases: ["dependabot schedule too frequent", "cron minimum interval"]
trigger-on: ["dependabot-version-updates", "cronjob-schedule"]
---

## Dependabot rejects any cron that fires more often than once every 24 hours

A `schedule.interval: "cron"` entry is validated against a hard minimum interval of 24 hours, and the validator reports `Cronjob expression '<expr>' has a minimum interval of 1 hours which is less than the minimum allowed interval of 24 hours`. The failure is not a degradation: the whole `dependabot.yml` is declared invalid, so every ecosystem in that file stops opening update pull requests — and nothing in the repository surfaces as broken, because the error lives only in the Dependabot config check on the pull request and in the dependency-graph update log. A multi-hour window such as `0 8-11 * * 1-5` is therefore not a way to retry a missed run; the only expressible cadence is a single firing per day (or per week/month), so widen reliability by picking a later hour, not by adding hours to the expression.
