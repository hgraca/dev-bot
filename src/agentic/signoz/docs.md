---
title: "SigNoz"
description: "Observability platform integration."
commands: ["find-db-performance-issues"]
mcps:
  signoz: "Observability — dashboards, alerts, queries"
---

SigNoz observability platform integration: the MCP server (dashboards, alerts, queries, views,
investigation, ClickHouse queries, docs search) plus the agent skills that teach it, installed from
upstream `SigNoz/agent-skills`.

The MCP server runs **inside our own SigNoz stack**, not on your machine — nothing is started by
`devbot up` for this module, and no docker container is involved. The module is a declaration: the
endpoint, the header the API key travels in, and the skills.

## Configuration

| Setting             | Where                                                    | Default                                   |
| ------------------- | -------------------------------------------------------- | ----------------------------------------- |
| `signoz.mcp_url`    | `.devbot.project.jsonc` (wins) or `.devbot.global.jsonc` | `https://signoz-mcp.internal.example/mcp` |
| `SIGNOZ_AUTH_TOKEN` | the shell that launches `devbot` (profile)               | —                                         |

```jsonc
// .devbot.project.jsonc — point one project at its own stack
{ "signoz": { "mcp_url": "https://signoz-mcp.staging.internal.example/mcp" } }
```

The endpoint is deployment configuration, so it lives in the config — the shipped global default is
seeded by the `1.28.0` migration and carried by `.devbot.global.dist.jsonc`; the module itself
declares no default. The value is read when the harness config is generated, so it takes effect on
the next `devbot init` / `devbot reinit` — the registered entry is refreshed when the resolved URL
differs from what the config holds.

The manifest authenticates with a **token**, not OAuth: `"oauth": false` tells opencode to skip its
automatic OAuth discovery, and the key travels as the `SIGNOZ-API-KEY` header (the server's
per-request auth mode). It stays an `{env:SIGNOZ_AUTH_TOKEN}` token, which each harness expands
natively at launch, so the secret is never written into `opencode.jsonc` or `.mcp.json`. Export it in
the shell that starts `devbot` — `devbot up` loading `.env` is for compose interpolation and cannot
export into the harness. Create the key from a service account in the SigNoz UI (Settings → Service
Accounts, Admin only).

The module ships the server `enabled: false`: it is registered but not started until you flip it on
in your harness config (Claude Code omits a disabled server entirely — `.mcp.json` has no per-server
switch).

## Tool surface and versions

There is no pinned server version to document here any more: the MCP server ships with the SigNoz
stack, so its tool surface moves when that stack moves. Treat a remembered response shape as unverified
and check the live server — `tools/list` for names and parameters, and the tool's own description for
what a result carries.

Two things that _have_ moved, for anyone reading older notes:

- **v1.0.0 (2026-11)** changed the tool surface: parameter names were made consistent, the
  time-windowed tools now accept RFC 3339 dates and relative windows (`now-1h`), and tool errors
  carry a stable code — calls written against pre-1.0 names and shapes need re-checking.
- Response envelopes were never uniform: some tools return a JSON string, others an object, and field
  keys differ between logs and traces. An unknown filter key is reported in the result (a `warning`
  payload) rather than failing the call, so read the warning before concluding "nothing matched", and
  discover keys with `signoz_get_field_keys` first.

## See also

- [Module Reference](/module-reference) — full module directory
