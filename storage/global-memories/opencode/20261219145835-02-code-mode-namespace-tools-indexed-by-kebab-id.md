---
date: 2026-12-19
keywords: ["opencode", "code-mode", "execute", "mcp-tools", "kebab-case"]
aliases: ["Code Mode tool path", "tools namespace kebab id"]
---

## Code Mode `execute`: namespace tools are indexed by their kebab-case MCP id

Inside an `execute` script a server's tools hang off the namespace object under the tool's own MCP id in kebab-case — `tools.<namespace>["<tool-id>"]` — and never as a camelCase method: calling `tools.context7.resolveLibraryId(...)` answers `Unknown tool 'context7.resolveLibraryId'. Did you mean tools.context7["resolve-library-id"]?`. Ask `search({ namespace: "<name>" })` once; it returns each tool's exact `path` and `signature`, which is where the bracket form appears. A tool whose schema is a single `args` array takes `{ args: [ ...argv ] }`, one element per argument.
