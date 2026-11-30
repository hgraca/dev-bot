---
date: 2026-11-20
keywords: ["devbot", "config-shape", "mcp-servers", "project-for-path", "discriminator"]
---

# A config shape discriminator must be key presence, not value type

`project-for-path --key mcps` read the per-server map as the keys of `mcp`, which is the v1 shape. opencode-v2 nests them under `mcp.servers`, so the tool reported one bogus server named `servers` — and because that report is how a session answers "what is wired and enabled right now", the blindness is what let a live server nobody's config declared go unnoticed.

The first fix unwrapped on value shape (`servers = mcp["servers"] if isinstance(mcp.get("servers"), dict) else mcp`), which a review correctly rejected: a malformed v2 config (`"servers": "bad"`) then fell back to the v1 reading and reported the wrong servers. Presence decides the shape; a non-object `servers` is an error, not a v1 map. Same rule the status field needed: v2 writes `disabled: true` where v1 writes `enabled: false`, so one helper interprets both spellings and rejects a non-boolean flag rather than trusting truthiness — `disabled: false` is exactly what re-enabling persists, the one input a truthy check gets wrong.

`src/harnesses/opencode-v2/stats.py` already carried the nesting sniff; the resolver was the outlier. Two readers of one shape will drift — a `src/_shared` helper is the fix if a third ever appears.
