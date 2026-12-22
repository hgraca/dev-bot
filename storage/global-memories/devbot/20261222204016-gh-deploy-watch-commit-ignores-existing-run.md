---
date: 2026-12-22
keywords: ["devbot", "gh-deploy-watch", "github-actions"]
aliases: ["gh-deploy-watch timeout with existing run", "deploy watch no run matched"]
---

## `gh-deploy-watch --commit <sha>` waits only for a run created after the watch starts

When a run for the commit already exists — e.g. a merge just triggered it and you start watching a moment later — `gh-deploy-watch --commit <sha> --workflow <name>` keeps polling for a _new_ run, waits out the full `--timeout` and exits `4` with `no run matched` while naming the newest existing run and suggesting `--last`. Pass the run id as the positional argument, or `--last` to report the newest existing run instead of waiting. Do not read exit `4` as "the workflow never ran".
