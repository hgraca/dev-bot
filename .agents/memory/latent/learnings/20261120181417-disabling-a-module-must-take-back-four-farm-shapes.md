---
date: 2026-11-20
keywords: ["devbot", "disable", "symlink", "farm", "skills", "tools"]
aliases: ["disabled module keeps skills", "unlink all four farms", "disable does not unload"]
see: ["learnings/20261120143259-command-farm-reconciles-and-owns-its-links.md"]
---

# Disabling a module must take back four farm shapes, not one

`modules.<name>: false` unloads a module's **init**, not what a previous init already installed. Before
this change only agents and commands were unlinked, so a module disabled for cost or policy still
loaded its skills and still exposed its MCP tools — silently, because `devbot init` simply skipped it
and nothing enumerated the farm.

Four shapes, four different unlink techniques:

| Farm     | Layout                                       | Unlink                                                        |
| -------- | -------------------------------------------- | ------------------------------------------------------------- |
| Agents   | `<devbot_dir>/agents/<name>.md`              | per-link, flat                                                |
| Commands | `<devbot_dir>/commands/devbot/<name>.md`     | per-link, flat                                                |
| Tools    | `<devbot_dir>/tools/<name>.mcp.sh`           | per-link, flat                                                |
| Skills   | `<devbot_dir>/skills/devbot/<module>/<name>` | the **module directory**, and the legacy module-level symlink |

Skills are the trap. The farm is one directory per module, so the unlink walks that directory and then
`rmdir`s it — and two other shapes exist: a module may link at its **generated** store
(`storage/<module>/skills`, opted in by a `.devbot-generated` sentinel) rather than the committed
`skills/`, and the previous farm shape is a single symlink **at** the module name rather than a
directory of links. Ownership therefore has to accept either skills dir, and equality with the
directory itself — a skill link points at `<module>/skills/<name>`, not below it.

## Unlink before you link

`_link_modules` now resolves the disabled set first and runs two passes: **unlink the disabled
modules, then link the enabled ones**. One chronological pass loses a name two modules share — the
enabled module refuses a link that is not yet its own, then the disabled module's unlink removes it,
leaving the name absent until the next run recreates it. The order is load-bearing, not cosmetic: the
collided-name test fails under link-first.

## The rule every path now follows

A link is the harness's only if its resolved target is inside the module's own source dir. Anything
else — another module's, a user's own, a path escaping through `..` — is warned about and left. That
single predicate (`_link_is_owned_by`) serves all four link phases and all four prune phases; getting it
into only the prune is what let a foreign link be replaced during the link phase.
