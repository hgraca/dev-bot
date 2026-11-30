---
date: 2026-11-25
keywords: ["pr-open", "worktree", "gh-create-pr", "pull-request"]
aliases: ["pr-open wrong branch", "pr-open main checkout"]
superseded_by: ["learnings/20261127083518-pr-open-takes-cwd-because-mcp-has-none.md"]
---

# `pr-open` pushes the checkout it runs in

> **Superseded by** `learnings/20261127083518-pr-open-takes-cwd-because-mcp-has-none.md` (2026-11-27) — `pr-open` now takes `--cwd`, and its typed forms refuse without it.

## The trap

`devbot tool pr-open` (and its MCP form) pushes and creates the pull request in the **current
checkout**. Run from the repository root during worktree work, it pushes the root's branch — in this
repo a `main` that is routinely diverged (ahead of _and_ behind `origin/main`) — and stops with
`FATAL: push failed … non-fast-forward` before creating anything. The task branch may already be
pushed by `worktree.sh push`, so the failure looks unrelated to the pull request.

## The rule

Run `pr-open` from the worktree that holds the branch (set the tool's working directory, or `cd`
there). `gh pr view` / `gh api` are repo-scoped and safe from anywhere; the push-and-create step is
not.
