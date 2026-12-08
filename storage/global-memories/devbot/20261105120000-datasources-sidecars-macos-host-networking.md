---
date: 2026-11-05
keywords: ["devbot", "datasources", "docker", "opensearch"]
---

## DevBot datasources sidecars need host networking on macOS Docker Desktop

OpenSearch and S3 datasources run as sidecars with `network_mode: host` (`src/agentic/datasources/compose.tpl.yml`), and the rendered config points the harness at `http://127.0.0.1:<port>/mcp`. Host networking is a Linux capability: on macOS the container's `127.0.0.1` is the Docker VM's loopback, so `devbot datasources reload` reports the sidecar "running but does not answer" and the MCP never registers. Three things must all be true — Docker Desktop → Settings → Resources → Network → **Enable host networking** (4.34+, off by default; verify with `lsof -iTCP:<port> -sTCP:LISTEN`, which then shows `com.docker`); the MCP entry flipped from its shipped `"enabled": false` to `true` in `opencode.jsonc` (the `init.sh` design is "one flag turns it on"); and a session reopen, because MCP servers connect only at session start. When the source is a VPC-only endpoint, macOS additionally needs a scoped resolver (`/etc/resolver/<suffix>` → the VPN's DNS) and containers need `dns` in the Docker Engine config, since the sidecar resolves through `192.168.65.7` rather than the host's scoped resolvers.
