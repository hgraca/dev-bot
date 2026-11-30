---
date: 2026-11-29
keywords: ["devbot", "modules", "codebase_index_provider", "enablement"]
trigger-on: ["devbot-module-enablement"]
---

## An explicit `modules` entry beats the engine-selector key

`_devbot_get_disabled_modules` treats an explicit `modules` value as authoritative, then appends the engine `codebase_index_provider` did **not** select. So shipping `"opencodebase-index": false` in the dist config silently wins over a user who later pins that provider: the key names an engine the disabled set switches off, leaving no engine at all, while the config claims one is selected. Selector keys are the switch; the dist config and any migration must write **no** module entry for a selectable engine, or they will contradict the selection they ship with.
