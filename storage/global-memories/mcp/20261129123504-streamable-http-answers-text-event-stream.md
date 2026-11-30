---
date: 2026-11-29
keywords: ["mcp", "streamable-http", "sse", "json-rpc"]
trigger-on: ["mcp-streamable-http-client"]
---

## A streamable-HTTP MCP client must decode `text/event-stream`

The server advertises `Accept: application/json, text/event-stream` and commonly answers with SSE framing — `event: message` then `data: {…}` — not a bare JSON object. A client that does `json.loads(body)` treats every successful `tools/call` as a transport failure. Decode the last `data:` line as JSON, keeping bare-JSON and HTML-error bodies distinguishable, and treat a top-level `error` member as a failed call rather than an empty success. Local testing against a server that happens to answer plain JSON hides the bug entirely.
