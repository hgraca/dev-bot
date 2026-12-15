---
date: 2026-12-14
keywords: ["github", "api", "git-trees", "contents", "default-branch"]
aliases: ["gh api contents", "tree listing has no file content", "default_branch lookup"]
---

## The git-trees API returns paths only, and repo lists carry no default branch

`GET /repos/{owner}/{repo}/git/trees/{ref}?recursive=1` returns paths, modes and SHAs — never file
content — so a decision that needs what a manifest or workflow actually says (a `kind`, a trigger,
a sync policy) cannot be made from the listing alone: list the paths, then fetch each candidate with
`GET /repos/{owner}/{repo}/contents/{path}?ref={ref}` (raw body via
`-H 'Accept: application/vnd.github.raw'`, base64 JSON without it). And `gh repo list --json` exposes
no default-branch field, while both endpoints need a ref: read it once per repo from
`gh api repos/{owner}/{repo} --jq .default_branch` instead of assuming `main`.
