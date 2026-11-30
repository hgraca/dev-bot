---
date: 2026-11-29
keywords: ["devbot", "module-gate", "dist-default", "modules-map"]
aliases: ["absence means enabled", "module reads disabled unexpectedly", "herdr disabled by default"]
---

# A module absent from the machine config is NOT necessarily enabled

`_devbot_module_enabled <name>` and `_devbot_get_disabled_modules` answer two different questions, and reading only the second gives the wrong answer.

- `_devbot_get_disabled_modules` resolves the `modules` maps (global ∘ per-project) and treats **absence as enabled**. That is the resolver's contract, and it is what `devbot list` and the per-project wiring use.
- `_devbot_module_enabled` — the gate every module's install/update script runs — asks that resolver first and then, when the machine's config names the module **nowhere**, falls back to the **shipped dist** (`.devbot.global.dist.jsonc`). A module the release ships disabled therefore reads as disabled on a machine that never wrote the key.

Consequence: `herdr` is `false` in the dist, so on a machine whose `.devbot.global.jsonc` has no `herdr` key the module is disabled — verified directly, not by reading the map:

```bash
bash -c 'source src/_shared/functions.sh; _devbot_module_enabled herdr && echo enabled || echo disabled'
```

The 1.25.0 migration writes the explicit `false` into configs, but that is belt-and-braces: the dist fallback already covers a config that never names the module, and a `version: ""` in the global config is not evidence of a stale gate.
