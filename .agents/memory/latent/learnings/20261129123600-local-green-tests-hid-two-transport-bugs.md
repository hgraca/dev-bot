---
date: 2026-11-29
keywords: ["codebase-index", "facade", "review-loop", "codebase-memory"]
---

# A green local suite hid two transport bugs in the facade

The `codebase-index` facade passed its whole suite locally while being unusable in two ways, and only the pull-request review loop found them.

## What the local tests could not see

- **SSE framing.** The hermetic unit tests stubbed the gateway, and the one live check ran against a gateway that answered bare JSON. The real `tools/call` answers `text/event-stream`, so every verb failed in production shape while the suite was green.
- **The envelope's exit code.** Nothing in the repo exercised the path a _served_ tool takes through `tools-mcp`; a test asserted exit 3 on the shim, which is exactly the code that turns the envelope into a tool error.

## What to do instead

Exercise the transport at least once against the real server shape, and test a served tool through its runner rather than as a bare script. A stubbed boundary proves the mapping, never the protocol.
