---
date: 2026-12-11
keywords: ["mcp", "streamable-http", "handshake", "session", "mcp-proxy"]
aliases: ["MCP client not initialized", "MCP-Protocol-Version missing", "dropped MCP session"]
---

## A streamable-HTTP MCP client must send notifications/initialized, and retry on a fresh session

A stateful streamable-HTTP MCP server may reject `tools/list` that arrives before `notifications/initialized`, and every request after `initialize` must carry the negotiated `MCP-Protocol-Version` header. A thin probe that only POSTs `initialize` and then `tools/list` works against a lenient server and fails against a strict one. A proxy in front of a stdio server can also drop a session mid-response (an incomplete ASGI response leaves the client hanging with an empty body); that is a transport flake, not a broken server, so a probe should retry once on a fresh session and DELETE every session it opened — including one whose initialize came back truncated. Under a test suite, leaked sessions accumulate for the server's lifetime.
