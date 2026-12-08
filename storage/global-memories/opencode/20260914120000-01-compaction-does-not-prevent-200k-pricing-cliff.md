---
date: 2026-09-14
keywords: ["opencode", "compaction", "context-window", "pricing-cliff"]
---

## `compaction.auto` does not prevent the Claude 200k long-context pricing cliff

Claude models carry a `context_over_200k` cost tier in the model schema (`opencode.ai/config.json`) — input/output pricing roughly doubles once total context exceeds 200k tokens. `compaction.auto` (in `opencode.json`) only fires when context is "full" relative to the model's _actual_ context window, which for extended-context Claude Sonnet/Opus can be ~1M tokens — so a session sails past the 200k billing cliff long before auto-compaction ever triggers, and there is no config option to set an independent "soft" compact threshold at 200k. Overriding `provider.<id>.models.<modelId>.limit.context` to force an earlier trigger (e.g. 180k) is tempting but dangerous: if the harness's fixed floor (system prompt + tool schemas + instructions, resent on every turn regardless of compaction) is already near or above the chosen cap, compaction will thrash continuously — shrink the transcript, reload the floor, hit the cap again — without ever leaving room for real work. Measure the actual floor (start a fresh session, send a trivial message, read the reported token count) before choosing any cap value.
