---
date: 2026-11-27
keywords: ["pr-open", "cwd", "mcp", "worktree", "tools-mcp"]
aliases: ["pr-open wrong branch", "pr-open main checkout", "mcp tool working directory"]
supersedes: ["learnings/20261125223843-03-pr-open-acts-on-the-checkout-it-runs-in.md"]
---

# `pr-open` acts on the checkout it is given, because the MCP route has no cwd

## The trap

`devbot-tools` spawns every tool with `Bun.spawn([...])` and no `cwd`, so an MCP tool inherits the
**server's** working directory — the project root those servers were started in, never the session's
directory. `pr-open` resolves the branch, the remote and `HEAD` from its process cwd, so the MCP form
publishes the project root's branch: during worktree work that is a `main` that is routinely diverged,
and the call dies with `FATAL: push failed … non-fast-forward` before creating anything.

## The rule

A tool that acts on a checkout must take the path as an argument. `pr-open` now does: `--cwd
<checkout>`, which its typed forms (`--type proj-memories|global-memories|review-improvement`) require
and refuse without. The untyped form accepts it too, and the CLI equivalent still works — `cd` into the
worktree, or pass `--cwd`. Never rely on the caller's cwd for an MCP tool: it is the server's, not the
session's.
