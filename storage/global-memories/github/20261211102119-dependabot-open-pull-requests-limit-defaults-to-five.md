---
date: 2026-12-11
keywords: ["github", "dependabot", "open-pull-requests-limit"]
aliases: ["dependabot pr cap", "unlimited dependabot updates"]
trigger-on: ["dependabot-version-updates", "open-pull-requests-limit"]
---

## Dependabot's default open pull request limit is five, and omitting the key does not lift it

`open-pull-requests-limit` caps the version-update pull requests open at any time. Omitting the key leaves the default of **five**: once five are open, Dependabot reports a pull-request-limit error and raises nothing new until some merge or close. There is no "unlimited" value — `0` disables version updates entirely — so uncapping means setting a deliberately large number (the docs call this "effectively remove the open pull request limit"). Security updates are governed by a separate fixed limit of ten that the key cannot change. A config that looks minimal because it omits the key is silently the most throttled one.
