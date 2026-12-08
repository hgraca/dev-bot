---
date: 2026-09-14
keywords: ["devbot", "modules", "mcp", "init"]
---

## Disabling a module in an already-initialized project doesn't remove its MCP entry from `opencode.jsonc`

Setting `"modules": {"<name>": false}` in `.devbot.project.jsonc` and re-running `devbot init` does not remove that module's MCP block from an already-existing `opencode.jsonc` — the init log even reports `<name>: disabled per config — skipping` while the stale entry stays fully present. This is likely a side effect of the comment-preserving merge approach (see the existing `jsonc-mcp-merge-preserve-comments` note): init treats an existing `opencode.jsonc` as additive-only (skip adding newly-disabled modules) and never diffs/removes entries for modules disabled after the file was first generated. It compounds the already-documented `init-disabled-modules-parse-order` issue (stale `disabled_modules` parse before tool-init writes config). Confirmed independently for the `jetbrains` module: it also has a second, standalone registration path via a `<name>.mcp.json` file in `.opencode/` (for jetbrains, apparently written by the JetBrains/PhpStorm plugin) that gets merged into `opencode.jsonc` during `devbot init` regardless of the module's disabled state in config — the disable only suppresses the module-driven registration path, not this side-channel one. Workaround: hand-remove the MCP block from `opencode.jsonc` directly and set `"enabled": false` in the side-channel `*.mcp.json` file; this is not durable and will likely be re-added by the next `devbot update`.
