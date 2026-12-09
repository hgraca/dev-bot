---
date: 2026-12-08
keywords: ["devbot", "harness", "config precedence", "init", "dist template"]
---

# A project template must not seed a scalar that has a global default

## The trap

`src/tools/devbot-cli/init.sh` renders `.devbot.project.jsonc` from `.devbot.project.dist.jsonc`. The template carried `"harness": "opencode"`, and scalars resolve **project-first, then global** (`_devbot_get_config` → `resolve_project.py --setting`). So every project created by `devbot init` pinned itself to `opencode`: a user who set `"harness": "claudecode"` in `.devbot.global.jsonc` still got the opencode launcher, and it failed with `opencode binary not found`. `init` merges only `auto_recover` and `guards` from the global config, so the global value never reached the project file.

## The rule

A dist template states only values a project genuinely owns. A scalar with a documented global default must stay **absent**, so the documented fallback applies — that is what "project config states only its overrides" means, and the workspace block already follows it. Seeding the default converts a fallback into a pin: it looks identical in the file, but it outranks the global config forever, and no later edit to the global config can take effect.

## Residue to know about

Projects initialised before the fix keep the key; `init` is idempotent and returns early on an existing config, so it neither reads nor rewrites the value. Nothing distinguishes a seeded `opencode` from a deliberate pin, which is why the fix does not migrate them — `docs/configuration.md` documents that an unstated key inherits the global one.
