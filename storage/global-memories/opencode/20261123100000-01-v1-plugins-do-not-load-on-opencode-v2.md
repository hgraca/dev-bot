---
date: 2026-11-23
keywords: ["opencode", "plugin", "v2", "harness", "Plugin.define"]
aliases: ["failed to load plugin", "Plugin must export a default definition", "v1 plugin on v2 host"]
trigger-on: ["opencode-plugin-definition", "opencode-harness-selection"]
---

## V1 plugin implementations do not load on an OpenCode 2 host

A host running OpenCode 2.3.2 rejects every V1-shaped plugin with `failed to load plugin … Plugin must export a default definition with an id and an effect or setup function (cause: SchemaError(Missing key at ["default"]))`. V2 requires `Plugin.define({ id, setup(ctx) })`; the V1 form `export const OnHooks: Plugin = async ({ directory }) => ({ … })` has a named export and no default, so it matches neither shape. Observed live: dev-bot's own `.opencode/plugins/on-hooks.ts` and `mcp-sync.ts`, plus the npm package `opencode-pty@0.3.6`, failed on every boot — 7,861 logged failures across sessions — which silently disabled **every** module hook (guards, formatters, memory reindex, marker validation, auto-recover) while the TUI showed only noise. Diagnose by reading `~/.local/share/opencode/log/opencode.log` for `message="failed to load plugin"` and grouping by `target=`; `.agents/logs/hooks.log` staying empty is the corroborating signal, because nothing ever loaded to write to it. Two config facts decide the blast radius: `harness` in `.devbot.project.jsonc` **overrides** the global value for every registered project, so switching the global alone fixes nothing; and V2 auto-discovers `.opencode/plugins/`, so listing those paths again in the config's `plugin`/`plugins` array registers each one twice ("Duplicate plugin ID"). The supported migration is `harness: "opencode-v2"` plus `devbot reinit <project>`, whose `lib/migrate_v1.py` rewrites the config shapes, drops the dev-bot-owned V1 entries and `opencode-pty`, and relinks the V2 plugin packages.
