---
date: 2026-11-29
keywords: ["devbot", "migrations", "_migration_tools_dir", "shell"]
trigger-on: ["devbot-migration-helper"]
---

## Migration helper paths: `$(_migration_tools_dir)`, never `${_migration_tools_dir}`

`_migration_tools_dir` is a **function**; the variable form expands to an empty string under `set -u`-tolerant shells, producing a command like `python3 /read_jsonc.py`. The call fails, `|| true` swallows it, and the migration takes its fallback branch — silently doing the wrong thing rather than erroring. Any migration that reads a config value must fail loudly when its reader is missing, and a test must assert the branch that only the failing read can produce.
