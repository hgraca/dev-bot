---
name: devbot:amplitude
description: "Use when answering questions from Amplitude product data or instrumenting code with Amplitude events — charts, dashboards, funnels, retention, experiments, cohorts and taxonomy, through Amplitude's hosted MCP server. Triggers on 'amplitude', 'Amplitude chart', 'tracking plan', 'event taxonomy'."
---

# Amplitude — official hosted MCP server

The `amplitude` module wires Amplitude's **hosted MCP server** — the server
Amplitude builds and maintains — and vendors Amplitude's own skills. This skill
carries the part those skills do not: the availability gate, the region, and
authentication.

The module is opt-in and its server ships **disabled**. Enabling the module links
the skills but leaves the server off. Turn it on per harness:

- **opencode** — enable the `amplitude-<region>` entry — `amplitude-eu`, or
  `amplitude-us` when `amplitude.host` is `us` — in the generated `opencode.jsonc`
  (`enabled: true` on v1, `disabled: false` on v2) and restart — opencode reads
  its config once at startup.
- **Claude Code** — a disabled server is omitted from `.mcp.json`, so set
  `enabled: true` under the same `amplitude-<region>` key in the config and run
  `devbot reinit`; or add it at user scope with
  `claude mcp add --scope user --transport http amplitude-eu https://mcp.eu.amplitude.com/mcp`
  (use `amplitude-us` with `https://mcp.amplitude.com/mcp` when `amplitude.host` is `us`).

## Availability gate

Two independent switches must both be on before any Amplitude work runs:

```bash
devbot tool project-for-path <project> --key modules                    # absence => enabled
devbot tool project-for-path <project> --key mcps [--session-root DIR]  # server map
```

`modules` reports the module gate, merged project-over-global with absence
meaning enabled. `mcps` reports the generated harness config's per-server state,
keyed by server name — so resolve `amplitude.host` first (`eu` when unset) and
look for the `amplitude-<region>` entry, never a bare `amplitude`.
When the module is enabled but that entry is `disabled` or absent from `mcps`,
ask the user whether to enable the MCP before continuing. Never edit a config
silently. On yes, follow the steps above and restart the harness — MCP tools load
at start, so this session stays without Amplitude. On no, skip the Amplitude work
for the session.

A configured `enabled` server is necessary, not sufficient: it can still be
offline or unauthenticated. If the first call fails to connect or authorise, say
so and treat Amplitude data as unavailable for this session.

## Region

Amplitude runs one host per data-residency region, set by `amplitude.host`:
`eu` (default) or `us`. The wrong host does not error — OAuth fails or the client
lists no projects — so when the connection yields nothing, check the region
before concluding the data is missing. Confirm the organisation with
`get_amplitude_context` before querying a project id.

## Authentication

The server authorizes with **OAuth**; opencode detects the 401 and runs the
consent flow itself:

```sh
opencode mcp auth amplitude-eu     # or amplitude-us, matching amplitude.host
```

In Claude Code, run `/mcp` and follow the browser flow. OAuth tokens live with
the host, never in the project config — the service-account path below is the
exception, and its token belongs in the environment, never in a committed config
file. Every call is limited by the signed-in user's
permissions, including the `Use MCP (read)` and `Use MCP (write)` RBAC actions,
which are enforced per project — a write can be refused even for an
administrator, and a refusal is a permission answer, not a bug to retry.

**Non-interactive sessions** (CI, service accounts) — Enterprise plans only: a
service account exchanges its client id and secret at
`https://mcp.eu.amplitude.com/token` (`https://mcp.amplitude.com/token` in the
US) for a short-lived access token, sent as `Authorization: Bearer <token>`. This
module emits no `headers` entry, so that path needs one added to the server;
surface that and stop rather than concluding Amplitude is unusable.

## Which skill to use

The vendored skills are the working instructions; this one only gets you
connected. Route by task:

- **Instrumenting a change** — start at `instrument-pr`. It reads the tracking plan through the MCP, analyses the diff, and reuses existing events and properties before creating any. `add analytics to this change`, `add tracking`, `what should I track here` and `instrument this PR` all belong to it.
- **Answering a data question** — `create-chart`, `create-dashboard`, `analyze-chart`, `analyze-dashboard`; `analyze-experiments` and `monitor-experiments` for tests.
- **Taxonomy and governance** — Amplitude's tracking-plan tools directly: read before writing, and propose the change before applying it.

Never hand-roll a chart definition or an event name from memory. The taxonomy in
the organisation is the contract; read it first, and reuse what exists.

## Output

- Name the project, the chart and the time range behind any number you report,
  so the answer is reproducible.
- Link what you touched rather than pasting raw JSON or whole chart dumps.
- Surface a refused write, an empty result and a dropped filter explicitly
  instead of reporting them as "nothing there".
