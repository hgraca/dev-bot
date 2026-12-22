---
date: 2026-12-22
keywords: ["resolve_setting", "config-resolution", "polyrepo", "session-root"]
aliases: ["one config resolver", "config value resolution"]
see: ["ADRs/20261021100201-polyrepo-owning-project-contract.md", "ADRs/20261217220000-polyrepo-root-is-locally-declared.md"]
---

## One shared resolver owns every config value

`resolve_project.resolve_setting` is the only implementation of dev-bot config resolution: scalars resolve project-first then global then default; top-level maps (`modules`) merge per key with the governing project winning; `datasources` is the governing project's opt-in list and never falls back to the global catalogue (the global key is the catalogue); `default_config()` is the single lookup for the machine-wide config; and in a session running in a registered polyrepo the polyrepo's config governs its children, except `workspace.type` and `project_name` (session root: `--session-root`, then `DEV_BOT_PROJECT_ROOT` / `DEV_BOT_SESSION_ROOT`, then cwd). Every tool and helper (`project-for-path`, `git-force-push`, `project-memory`, `module_gate`, `_devbot_module_flag`, datasources selection and demand, `memory_collections`, `search-memories`, `git-report`, `codebase-index`, `mcp_translate`) routes through it or its CLI face (`resolve_project.py --setting` / `--governing`); tools whose value depends on governing accept `--session-root` so they cannot disagree with `project-for-path`. `resolve_setting` with an empty `project_root` returns the `datasources` default, while an empty `config_path` deliberately skips the global fallback (git-report's own-type check). 2026-12-22, ARC-1260 / PR #380.
