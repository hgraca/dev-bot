---
name: devbot:amplitude
description: "Use when answering questions from Amplitude product data or instrumenting code with Amplitude events — charts, dashboards, funnels, retention, experiments, cohorts and taxonomy, through Amplitude's hosted MCP server. Triggers on 'amplitude', 'Amplitude chart', 'tracking plan', 'event taxonomy'."
---

# Amplitude — official hosted MCP server

The `amplitude` module wires Amplitude's **hosted MCP server** — the server
Amplitude builds and maintains — and vendors Amplitude's own skills. This skill
carries the part those skills do not: the availability gate, the region, and
authentication.

The module is opt-in, and `modules.amplitude: true` is its only switch: it links
the skills and registers the region's server, enabled. A machine default of
`false` leaves the project without a server. To opt in:

```jsonc
// .devbot.project.jsonc
{ "modules": { "amplitude": true } }
```

Then run `devbot reinit .` and restart the harness — MCP servers load at start.

## Availability gate

One switch decides whether Amplitude work may run:

```bash
devbot tool project-for-path <project> --key modules                    # merged map
devbot tool project-for-path <project> --key mcps [--session-root DIR]  # server map
```

`modules` reports the map merged project-over-global. `amplitude` ships
disabled, so a project that names it nowhere has no server: only an explicit
`true` turns it on. When the map disables it, or leaves it to that shipped
default, there is no server and no work: ask the user whether to opt in, and
never edit the config silently. Skip the Amplitude work for the session
otherwise.

When the module is on, `mcps` should list the region's server as `enabled`:
resolve `amplitude.host` first (`us` when unset) and look for the
`amplitude-<region>` entry, never a bare `amplitude`. An entry that is `disabled`,
stale or missing means the project needs `devbot reinit .` — say so; do not
hand-edit the config.

A registered server is necessary, not sufficient: it can still be offline or
unauthenticated. If the first call fails to connect or authorise, say so and treat
Amplitude data as unavailable for this session.

## Region

Amplitude runs one host per data-residency region, set by `amplitude.host`:
`us` (default) or `eu`. The wrong host does not error — OAuth fails or the client
lists no projects — so when the connection yields nothing, check the region
before concluding the data is missing. Confirm the organisation with
`get_amplitude_context` before querying a project id.

## Authentication

The server authorizes with **OAuth**; opencode detects the 401 and runs the
consent flow itself:

```sh
opencode mcp auth amplitude-us     # or amplitude-eu, matching amplitude.host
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
`https://mcp.amplitude.com/token` (`https://mcp.eu.amplitude.com/token` in the
EU) for a short-lived access token, sent as `Authorization: Bearer <token>`. This
module emits no `headers` entry, so that path needs one added to the server;
surface that and stop rather than concluding Amplitude is unusable.

## Which skill to use

The vendored skills are the working instructions; this one only gets you
connected. Route by task:

- **Instrumenting a change** — start at `instrument-pr`. It reads the tracking plan through the MCP, analyses the diff, and reuses existing events and properties before creating any. `add analytics to this change`, `add tracking`, `what should I track here` and `instrument this PR` all belong to it.
- **Answering a data question** — `create-chart`, `create-dashboard`, `analyze-chart`, `analyze-dashboard`; `analyze-experiments` and `monitor-experiments` for tests.
- **Taxonomy and governance** — Amplitude's tracking-plan tools directly: read before writing, and propose the change before applying it.

At Get-e, load `devbot:amplitude-conventions` alongside any of these before a write, a tracking
spec or tracking code: its naming, reuse and branch rules override generic advice.

Never hand-roll a chart definition or an event name from memory. The taxonomy in
the organisation is the contract; read it first, and reuse what exists.

## Output

- Name the project, the chart and the time range behind any number you report,
  so the answer is reproducible.
- Link what you touched rather than pasting raw JSON or whole chart dumps.
- Surface a refused write, an empty result and a dropped filter explicitly
  instead of reporting them as "nothing there".
