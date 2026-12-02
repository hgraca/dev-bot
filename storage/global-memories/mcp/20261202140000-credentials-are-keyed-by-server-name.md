---
date: 2026-12-02
keywords: ["mcp", "oauth", "server-name", "credentials", "opencode"]
aliases: ["MCP auth per server name", "regional MCP server key"]
trigger-on: ["mcp-server-naming", "mcp-oauth-multi-tenant"]
---

## MCP OAuth credentials are keyed by server name, so one service needs one name per tenant

OpenCode stores MCP authentication per **server name**, not per URL. Two projects that point at
different endpoints of the same service but register the same server key share a single credential
entry: signing in on one silently rewrites the token the other uses, and calls then fail
authorisation against the wrong tenant — or succeed against it.

Name the server for the thing that varies. `netsuite-<account_id>` keeps a production and a sandbox
account independently authenticated; `amplitude-eu` / `amplitude-us` keep the two data-residency
regions apart. The name also drives the harness manifest filename and the prune keep-set, so it has
to be decided once, in the module's `init.sh`, rather than assumed to be the module name.

Corollary for tests: assert that two configurations produce two different server keys — the
collision is invisible to a single-configuration test, because one credential works fine until a
second project exists.
