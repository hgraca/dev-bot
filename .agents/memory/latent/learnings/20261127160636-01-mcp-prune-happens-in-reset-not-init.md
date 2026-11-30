---
date: 2026-11-27
keywords: ["devbot", "mcp", "reset.sh", "init.sh", "module enablement"]
aliases: ["disabled module still answers", "stale MCP entry", "opencode.jsonc prune"]
see: ["learnings/20261113105645-module-enablement-gates-mcp-not-hooks.md"]
---

# A disabled module's MCP entry is pruned by reset.sh, not by init.sh

## The trap

Disabling a module stops its server being **registered**, but nothing in `init.sh` removes an
entry an earlier render already wrote — `_register_module_mcps` only iterates enabled modules and
`merge-mcp` is add-only. It is tempting to conclude from that alone that a disabled module keeps a
live server forever. It does not: `src/harnesses/opencode-v2/reset.sh` (`_prune_mcp_key`) and
`src/harnesses/opencode/reset.sh` remove the entry **by name**, and `bin/init.sh` runs the harness
reset before wiring (`_run_reset`, `bin/init.sh:769`) on every reinit and auto-reinit.

So the invariant has two writers, and they disagree:

| Writer                                      | Rule                                             | Scope                                                                                                 |
| ------------------------------------------- | ------------------------------------------------ | ----------------------------------------------------------------------------------------------------- |
| `reset.sh`                                  | remove the key unconditionally                   | canonical `mcp.json` keys, v2 plugin entries, dynamic `<name>.mcp.json`, `mcp.dynamic.json` producers |
| `init.sh` → `_reconcile_native_module_mcps` | leave an entry whose URL is not the module's own | `websearch` (native-redundant modules) only                                                           |

Because reset runs first, a project that configured its own MCP server under a module's name loses it
on the next reinit, while init's own comment states the opposite intent. A patch adding a _second_
conditional prune to `init.sh` was written and dropped in [GET-E/dev-bot#225](https://github.com/GET-E/dev-bot/pull/225):
it duplicated a live mechanism, covered less (canonical manifests only — invisible to `kctl-*`,
`ds-*`, `jetbrains`, `netsuite`), and was a no-op on the reinit path.

## How to reason about it

When adding or explaining a prune/cleanup in a harness, grep **both** `init.sh` and `reset.sh` (and
both harnesses) before asserting a mechanism is absent. The asymmetry also means:
`init.sh` alone registers and never prunes; `reset.sh` prunes and never registers; `bin/init.sh`
couples them. A direct `init.sh` invocation is therefore a different world from `devbot reinit`.

The open design question — one ownership rule or two, and whether to record what registration wrote
rather than re-deriving it from the current manifest — is captured in
`work/todo/20261127-142438-01-mcp-prune-ownership-rule/`.
