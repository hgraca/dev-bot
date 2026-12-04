---
date: 2026-12-03
keywords: ["github", "event-streams", "event-subscriptions", "403"]
aliases: ["gh event listen 403", "Event subscriptions are not enabled for this account"]
trigger-on: ["github-event-streams", "gh-event-listen"]
---

## GitHub Event Streams is a per-account waitlist, and `--help` cannot tell you whether you are on it

`gh event listen` is a preview feature — `github.com` only, enabled per account — and until the account is granted access every call fails with `HTTP 403: Event subscriptions are not enabled for this account`. `gh event listen --help` and `gh event --help` both exit 0 regardless, so a capability probe built on `--help` reports the feature as available and the failure surfaces only on the first real listen: treat that 403 as "poll instead", never as a fatal error, and say which transport actually did the waiting. Enrolment is a waitlist form (`https://gh.io/event-streams-signup`, docs at `https://gh.io/event-streams-docs`), never a settings toggle — a user token needs that user's account enabled, while a GitHub App installation token, Actions' `GITHUB_TOKEN` included, needs the user, organisation or enterprise the app is installed on, which does not cover members' own tokens. `gh event subscription list` is the cheap check afterwards: 403 means still not enrolled, a list (possibly empty) means it is. Subscriptions are the other operational cost: `gh event listen` creates or reuses one per resource and event set, never deletes it, they expire after 24 hours, and an account may hold 100.
