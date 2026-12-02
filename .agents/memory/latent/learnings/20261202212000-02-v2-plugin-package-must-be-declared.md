---
date: 2026-12-02
keywords: ["required-plugins", "opencode-v2", "plugin-package", "init"]
---

# A harness-owned v2 plugin package must be declared or init deletes it

`src/harnesses/opencode-v2/hooks/<dir>/index.ts` is linked as a plugin package by `_link_harness_hooks`, and seven lines later `_retire_stale_plugin_dirs` removes every package under `.opencode/plugins/` that `required-plugins.jsonc`'s `server` list does not name. A new package therefore ships as a file that exists in `src/`, is linked, and is then deleted on every `init` — silently, because nothing else reads that list.

## Consequences

A feature whose host half lives in a new package is inert in every installed project while the test suite stays green, which is exactly the shape of defect the list exists to prevent.

## The guard

`src/harnesses/opencode-v2/tests/init_plugins_tests.bats` carries both a per-package mirror test and a generic one, "every hook package is declared, so no package is retired on the next init". The generic test walks `hooks/*` for `*/index.ts` **and bare `*.ts`** (minus `*.test.ts`), because `_link_harness_hooks` turns both into packages and `.ts` files are easy to forget.
