---
date: 2026-12-14
keywords: ["devbot", "cli", "tool", "dispatch", "bin/devbot"]
---

# A devbot tool is invoked as `devbot tool <name>`, not `devbot <name>`

`bin/devbot` refuses a bare unknown word ("Unknown command: '…'") — only listed subcommands (`install`, `update`, `list`, `tool`, …) and flags start a harness. Tool scripts under `src/<area>/<module>/tools/` are reached only through `devbot tool <name> [args…]` (which also accepts the `<name>.mcp` form). A module's agent-facing text (SKILL.md, docs, error messages) that says `devbot autobot comment` tells the agent to run a command that does not exist; the fix is `devbot tool …`. Verify a documented command before trusting it: `./bin/devbot tool <name>` prints its usage.
