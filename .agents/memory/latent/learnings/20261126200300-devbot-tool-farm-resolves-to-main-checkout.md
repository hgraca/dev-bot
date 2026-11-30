---
date: 2026-11-26
keywords: ["devbot", "worktree", "tool-farm", "mcp-meta"]
aliases: ["devbot tool runs the wrong copy", "changed tool not picked up in a worktree"]
---

# A linked worktree's `devbot tool` resolves to the main checkout's script

## The trap

`.agents/tools/*.mcp.sh` is an install-generated farm of symlinks into `<main-checkout>/src/agentic/...`, and it lives in the main checkout, not in a linked worktree. Running `devbot tool <name>` (or the harness's MCP tool, which is served from the same farm) while working in a worktree therefore executes the _main_ checkout's script: a tool change made in the worktree is silently not exercised, and a new flag fails with `unrecognized arguments` even though the worktree's source has it.

## What to do

Invoke the worktree's own wrapper by path when verifying a change:

```bash
bash <worktree>/src/agentic/<module>/tools/<tool>.mcp.sh --args
```

The MCP descriptors come from the farm too, so a new flag stays invisible to the client until the harness reloads — passing it through the wrapper's `args` works, but only against the script that carries it.

## Scope

This repository's worktree + symlink-farm wiring. Costs a debugging detour every time a tool's behaviour is verified from a worktree rather than the main checkout.
