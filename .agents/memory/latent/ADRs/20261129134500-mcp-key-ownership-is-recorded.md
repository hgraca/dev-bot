---
date: 2026-11-29
keywords: ["mcp", "prune", "ownership", "managed-deps", "disabled-module"]
aliases: ["mcp key ledger", "who owns an mcp server key"]
---

## MCP key ownership is recorded, not inferred

When a module is disabled, dev-bot's harness reset removes the MCP server keys that module declares — but it did so unconditionally, while `_reconcile_native_module_mcps` refused to remove an entry whose URL was not the module's own. Two opposite rules, and the one that ran first (`bin/init.sh` runs the reset before wiring) won, so a project's own server registered under a module's name was deleted silently and the loss read as a success line. The decision: dev-bot removes exactly the keys it wrote; a key the project added by hand is never removed, whatever the module's state. Ownership is recorded rather than inferred, reusing the `_MANAGED_DEPS_FILE` pattern (`<project>/.opencode/.devbot-managed-deps`) the harness already uses for packages — extend it to a key ledger that every writer records into: `_register_module_mcps`, `bin/init.sh`'s v1 registration, v2 plugin entries, and the dynamic producers (`kctl-*`, `ds-*`, `jetbrains-*`, `netsuite-*`). Both harnesses must reach one shared prune. Byte-equality was rejected because it breaks the moment a release changes a module's URL: the stale entry stops matching, stays registered with the module disabled, and the notice blames the project for dev-bot's own entry. Bootstrap rule: an install with no ledger records what the run registers and leaves every pre-existing entry alone, never falling back to equality — a stale entry that predates the ledger survives, which is the safe direction.
