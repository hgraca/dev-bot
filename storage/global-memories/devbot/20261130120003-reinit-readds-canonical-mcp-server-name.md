---
date: 2026-11-30
keywords: ["devbot", "mcp", "reinit", "opencode"]
---

## `devbot reinit` re-adds the canonical MCP server name beside a project's renamed one

When a project renames an MCP server to keep its credentials apart (`atlassian` →
`atlassian-hotels`), `devbot reinit` regenerates the module's canonical entry as well. Seen on
30 Nov: `opencode.jsonc` held both keys, while the canonical `atlassian` entry remained disabled; a later enable/auth step or a literal-name lookup could select the shared credential slot the rename exists to avoid.

Detection, one line:

```bash
devbot tool project-for-path . --key mcps | grep atl   # two keys = the stub is back
```

Fix is deleting the canonical line from `opencode.jsonc`; it takes effect without a reinit and
without re-authenticating. The project note that documented this was itself deleted with the module
directory, which is why the trap returned unnoticed — keep the note in a path outside that directory,
or expect to re-learn it.
