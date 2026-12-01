---
date: 2026-12-01
keywords: ["claude-code", "allowedTools", "cli", "permissions"]
aliases: ["allowed-tools flag", "headless tool approval"]
trigger-on: ["claude-cli-headless", "claude-allowed-tools"]
---

## `--allowedTools` is variadic, so it swallows the prompt that follows

`claude -p --allowedTools mcp__x__tool "the prompt"` exits with `Error: Input must be provided either through stdin or as a prompt argument when using --print`, because `--allowedTools` accepts a *list* of tool names — it consumes `"the prompt"` as another name — and no positional prompt is left. Put the prompt first and the flag last: `claude -p "the prompt" --allowedTools mcp__x__tool`. This is the shape an unattended audit needs (a headless run cannot answer a per-tool approval prompt, so the tool is refused and the capability goes unproven), and nothing local catches the mistake: it only fails when the CLI actually parses the argv, i.e. in the container. Note the alternative fix — writing `mcp__<server>__*` into a project's `permissions.allow` — moves every project's consent boundary and is a different decision entirely.
