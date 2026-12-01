---
date: 2026-12-01
keywords: ["github", "rename", "http-307", "gh-api"]
aliases: ["HTTP 307 failed to apply the repository settings", "repo renamed GET works PATCH fails"]
trigger-on: ["github-renamed-repository", "gh-api-write-after-rename"]
---

## After a repository rename, every `gh api` read succeeds and every write fails with HTTP 307

`gh api` follows the redirect for GET, so reads against the old `owner/name` keep working and give no
hint that anything moved. A `PATCH`/`POST` against the same old name is **not** followed: `gh` prints
bare `gh: HTTP 307` and exits non-zero, which a caller easily reports as a generic failure.

`GET-E/exchange-rate` had become `GET-E/exchange-rates`. An inventory of the repo (default branch,
protection, rulesets) all answered normally under the old name; only applying settings failed with
`ERROR: failed to apply the repository settings`. Resolve the canonical name before writing:

```bash
gh repo view <owner>/<old-name> --json nameWithOwner   # -> GET-E/exchange-rates
gh api repos/<owner>/<old-name> --include | grep -i '^location:'
```

Local `git remote` urls keep working through the redirect, so the remote being healthy is no evidence
the name is current — and a tracked devbot `projects` entry can be stale for the same reason.
