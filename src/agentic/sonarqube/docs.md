---
title: "SonarQube"
description: "Code quality and security — issues, quality gates, coverage, duplication and dependency risks."
mcps:
  sonarqube: "Code quality — issues, quality gates, coverage, duplication, dependency risks"
---

SonarQube integration: the official SonarQube MCP server plus the official
SonarQube agent skills. It works with SonarQube Cloud (EU and US) and with a
self-hosted SonarQube Server or Community Build.

## What it does

The module wires the [SonarSource/sonarqube-mcp-server](https://github.com/SonarSource/sonarqube-mcp-server)
as a **shared HTTP gateway per project and credential**: one container, named
`dev-bot-sonarqube-mcp-<project>-<hash>-<token-digest>`, serves every session
of that project sharing that token, so the JVM and analyzer sync happen once
rather than per session. The startup token determines the server's capabilities,
so a session with a different token gets its own gateway instead of inheriting
the first session's capability set. The harness entry stays stdio: the launcher
(`serve.mcp.sh`) ensures the project's container is running, waits for its
health endpoint, then bridges stdio JSON-RPC to its Streamable HTTP endpoint,
adding `Authorization: Bearer $SONARQUBE_TOKEN` to every request. Per-session
`SONARQUBE_ORG`, `SONARQUBE_TOOLSETS` and `SONARQUBE_READ_ONLY` travel as
request headers too, so those settings never change the shared container. The
container belongs to the `devbot` compose project and carries
`com.devbot.ephemeral: true`; `devbot down` stops it at last-session teardown.

The MCP server ships **wired but not started** (`enabled: false`), and the
module is disabled globally by default. Nothing runs — no container, no tool
schemas in context — until you turn both on.

The official skills come from
[`SonarSource/sonarqube-agent-plugins`](https://github.com/SonarSource/sonarqube-agent-plugins)
and are cloned and linked by the external-modules machinery when the module is
enabled: `sonar-list-projects`, `sonar-list-issues`, `sonar-fix-issue`,
`sonar-quality-gate`, `sonar-analyze`, `sonar-coverage`, `sonar-duplication`,
`sonar-dependency-risks`, `sonar-triage-dependency-risks`, and the
`sonar-integrate` setup walkthrough.

## Enabling it

1. Enable the module for the project in `.devbot.project.jsonc`:

   ```jsonc
   { "modules": { "sonarqube": true } }
   ```

   (or remove `"sonarqube": false` from your global config). Run `devbot reinit`.

2. Export the instance settings in the shell that starts DevBot:

   | Variable          | Cloud (EU)                         | Cloud (US)                  | Server                     |
   | ----------------- | ---------------------------------- | --------------------------- | -------------------------- |
   | `SONARQUBE_TOKEN` | required — user token              | required — user token       | required — **user** token  |
   | `SONARQUBE_URL`   | optional (`https://sonarcloud.io`) | `https://sonarqube.us`      | required — your server URL |
   | `SONARQUBE_ORG`   | optional — organization key        | optional — organization key | not used                   |

   The token is read from the environment; it is never written to a config
   file or a compose file.

3. Turn the MCP server on. On **opencode v2**, the server is registered
   disabled; toggle it on in the harness and it connects — the launcher starts
   the project's gateway and bridges to it. **Claude Code** has no per-server
   on/off: enabling the module wires it into `.mcp.json` and it starts with the
   session.

## Configuration

| Variable                    | Purpose                                                                       |
| --------------------------- | ----------------------------------------------------------------------------- |
| `SONARQUBE_TOKEN`           | Required. Per-request `Authorization` bearer; also seeds analyzer sync.       |
| `SONARQUBE_URL`             | Gateway target: Server URL, or `https://sonarqube.us` for Cloud US.           |
| `SONARQUBE_ORG`             | Cloud organization key — forwarded per request as the org header.             |
| `SONARQUBE_PROJECT_KEY`     | Optional default project key; removes the parameter from tool schemas.        |
| `SONARQUBE_TOOLSETS`        | Per-request toolset filter, e.g. `issues,quality-gates,coverage`.             |
| `SONARQUBE_READ_ONLY`       | Per-request `true` disables write operations (for example issue transitions). |
| `SONARQUBE_WORKSPACE_MOUNT` | `false` disables the read-only project mounts used by analysis tools.         |
| `SONARQUBE_WORKSPACE_MODE`  | Mount mode: `ro` (default) or `rw` if an analysis call must write.            |
| `SONARQUBE_MCP_IMAGE`       | Full image reference overriding the pinned `versions.env` tag.                |

On Cloud, `SONARQUBE_ORG` is optional: with a single organization the server
resolves it, and with several the agent can list them and choose one per call.
The gateway forwards it as a per-request header rather than baking it into the
container, so sessions with different organizations share the gateway safely.

The gateway container publishes a loopback port (`127.0.0.1:<port>`) allocated
once per gateway slug under `storage/sonarqube/<slug>/port` (base 18600). The
allocation persists across sessions; an allocation whose recorded project no
longer exists is reclaimed, a candidate already bound on the host is skipped,
and a persisted port is revalidated whenever its gateway is not running,
reallocating if another process now holds it. Its compose file is rendered into
`storage/sonarqube/<slug>/docker-compose.yml`; changing the project registry,
the mount settings or the pinned image updates that definition and recreates
the container on the next connect, which briefly drops any other live session's
connection. `SONARQUBE_URL` and `SONARQUBE_PROJECT_KEY` define the gateway's
target and are refused in place: a session asking for a different value fails
and points at `devbot down`, which clears the recorded identity and allocation
so the switch then succeeds.

`SONARQUBE_TOKEN` itself is never written to disk or the base compose. The
gateway slug carries only a short digest of it, isolating startup-token
capabilities across credential sets while letting sessions that share a token
share one container. The token override is applied only when the container is
created (interpolated by compose from the environment), and the bridge
authenticates every request with the session's own token. A second session
using the same token reuses the running gateway; if the image or mounts force a
recreate, the current session's token seeds the new container's analyzer sync.

The project directory is mounted at `/app/mcp-workspace`, so analysis tools read
files by relative path instead of receiving their content through the context
window. In a `workspace.type: "polyrepo"` session every registered project is
mounted read-only at `/app/mcp-workspace/<dir>` (same-named projects get a
path-hash suffix), and paths passed to analysis tools start with that directory
name. It is read-only by default; switch to `rw` only if an analysis call needs
to write there. Disable the mounts for very large trees.

The analyzers the server syncs at startup are kept in the shared named Docker
volume `devbot-sonarqube-mcp-storage` (mounted at `/app/storage`), so a restart
reuses them instead of re-downloading. Remove it with
`docker volume rm devbot-sonarqube-mcp-storage` to force a clean sync.

A cold start — image pull, container boot, analyzer sync — measures 29-46 s,
past opencode's 30 s default MCP timeout, which reports the enabled server as
`failed`. The manifest therefore ships `"timeout": 120000`. Later sessions of
the same project reuse the running container and skip that cost.

The image is pinned in `versions.env.dist` — the live `versions.env` beside it is
machine-local and gitignored — and pulled lazily the first time the MCP
starts; `devbot update` moves the machine's pin to the newest release. The server needs
Docker, and the connected SonarQube instance must be 2025.1 / Community Build
25.1 or later (Cloud is always supported). Because the launch is behind a
script, the "docker-only server" registration guard does not detect it: on a
machine without Docker the entry is still registered, but it is inert while
disabled and fails loudly at launch when enabled.

The official skills include `sonar-integrate`, which wires the separate
SonarQube CLI. DevBot already wires the MCP, so that skill is optional here.

## See also

- [MCP configuration](/mcp-config) — the canonical manifest schema, including per-server enablement
- [Module Reference](/module-reference) — full module directory
