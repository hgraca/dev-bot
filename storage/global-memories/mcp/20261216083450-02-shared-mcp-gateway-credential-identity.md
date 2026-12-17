---
date: 2026-12-16
keywords: ["mcp", "gateway", "streamable-http", "credential", "headers"]
---

## A shared MCP HTTP gateway must key its identity on its startup credential

An MCP server run over Streamable HTTP is not stateless in every dimension: its startup environment (notably an analyzer/auth token) determines the tool list and capability set, while per-request `Authorization` and narrow-scope headers (organization, toolsets, read-only) affect only the individual call. Sharing one gateway container across sessions with different startup credentials leaks the first session's capability set to the others, and recreating it whenever a token changes drops their connections. Key the gateway identity (container, runtime directory, loopback port) on a digest of the startup credential so sessions sharing a credential share the gateway and other credentials get their own; keep per-session settings in per-request headers rather than the shared definition; send the `MCP-Protocol-Version` that the `initialize` response negotiated, never the client's requested value; parse SSE streams line-wise so a CRLF split across chunks is not missed; and use hashes long enough (64-bit+) to serve as isolation boundaries rather than display labels.
