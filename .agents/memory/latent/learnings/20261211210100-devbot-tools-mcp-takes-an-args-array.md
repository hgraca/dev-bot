---
date: 2026-12-11
keywords: ["devbot-tools", "mcp", "search-memories", "git-report"]
aliases: ["args: Missing key", "Invalid arguments for tool"]
---

# devbot-tools MCP calls take `{args: [...]}`, not each tool's own flags

Every tool on the `devbot-tools` MCP server exposes one parameter, `args`, an array of CLI arguments. A call shaped like the underlying CLI — `{"query": "...", "format": "markdown"}` for `search-memories`, `{"format": "markdown"}` for `git-report` — is rejected with:

```
Invalid arguments for tool "devbot-tools_search-memories":
- args: Missing key
```

Pass the argv instead: `{"args": ["worktree", "devbot", "config"]}`. Some skills and docs describe the flag-shaped form, so an agent following them hits this on every call and silently falls back to bash; the `args` array is the only shape the server accepts.
