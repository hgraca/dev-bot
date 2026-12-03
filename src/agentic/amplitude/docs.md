---
title: "Amplitude"
description: "Read and edit Amplitude analytics, taxonomy and content from an agent, via Amplitude's hosted MCP server."
skills: ["amplitude", "amplitude-conventions"]
mcps:
  amplitude: "Amplitude organisation data — charts, dashboards, cohorts, experiments, events and properties"
---

Work with Amplitude from an agent: ask questions of the product data, build or read charts and
dashboards, check experiment results, and instrument a change against the taxonomy that already
exists.

## What it does

Wires Amplitude's **hosted MCP server** into the harness and ships the skills that teach an agent how
to use it. The server is Amplitude's own (`https://mcp.amplitude.com/mcp` for US residency,
`https://mcp.eu.amplitude.com/mcp` for EU; Streamable HTTP,
OAuth), so the tool surface tracks their releases rather than a dev-bot copy. Amplitude also runs a
public Docs MCP for its documentation; this module does not wire it — the two answer different
questions.

The skills come from two places:

- **`devbot:amplitude`** — this module's own, covering the module switch, the region, authentication
  and the routing rule into everything below.
- **`devbot:amplitude-conventions`** — Get-e's agreed Amplitude rules: event and property naming, the
  duplicate and reuse check, the tracking-plan branch workflow, reusable patterns, chart naming and
  tracking checks. It applies to every Amplitude write and to code that sends events.
- **Amplitude's official `builder-skills`**, vendored from
  [amplitude/builder-skills](https://github.com/amplitude/builder-skills) in two groups: the twelve
  `analytics-skills` (create and analyse charts, dashboards and experiments) and the three
  `engineering-skills` (`instrument-pr`, `product-diagnosis`, `instrument-mcp-server`). Two alias
  entries share one clone, because a group directory is the granularity the vendoring mechanism
  offers.

## Configuration

The module is **opt-in** — `modules.amplitude: true` is its only switch: it wires the skills and
registers the region's server, enabled. The server is declared by `init.sh` rather than in a
canonical `mcp.json`, because its URL depends on the region.

```jsonc
// .devbot.global.jsonc — machine default
"amplitude": { "host": "us" }

// .devbot.project.jsonc — overrides the global value for this project
"amplitude": { "host": "eu" }
```

`host` names the data-residency region: `us` (the default when unset) or `eu`. The two regions have
their own hosts, and the wrong one does not fail loudly — OAuth fails and the client lists no
projects — so an unrecognised value warns and registers nothing rather than pointing the server at a
host that answers with nothing.

There is no separate per-server switch, unlike a static manifest's module: a dynamic entry is
re-created whenever its definition differs from the config, so a harness toggle could never start it
durably. `modules.amplitude: false` retires the server on the next reinit.

```bash
devbot reinit .        # after changing amplitude.host or modules.amplitude
```

## Authentication

The server authorizes with **OAuth**, and every call is limited by the Amplitude permissions of the
user who signed in — including the `Use MCP (read)` and `Use MCP (write)` RBAC actions, which are
enforced per project and can refuse a write even for an organisation administrator.

```text
opencode mcp auth amplitude-us     # opencode: browser consent (amplitude-eu for the EU)
/mcp                            # Claude Code: run inside the session
```

For non-interactive agents, Amplitude offers **MCP service accounts** (Enterprise plans): exchange the
service account's client id and secret at `https://mcp.amplitude.com/token` (US) or
`https://mcp.eu.amplitude.com/token` (EU) for a short-lived
access token, and send it as `Authorization: Bearer <token>`. That path needs a `headers` entry on the
server, which this module does not emit; prefer OAuth for interactive sessions.

## Context gathering

When the module is enabled, its server reachable, **and** the request hints at product analytics —
metrics, funnels, retention, charts, dashboards, experiments, cohorts, taxonomy — the
`devbot:gather-context` skill makes the scout read the relevant charts and metrics and report them in
its context report, read-only. A session about unrelated code work never touches Amplitude. The
module switch and the reachability check live in the skill's Availability gate.

## See also

- [MCP configuration](/mcp-config) — the manifest schema and per-harness wiring
- [MCPs](/mcps) — the full server inventory
- [Amplitude MCP documentation](https://amplitude.com/docs/amplitude-ai/amplitude-mcp)
