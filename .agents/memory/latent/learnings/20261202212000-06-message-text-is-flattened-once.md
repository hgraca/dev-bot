---
date: 2026-12-02
keywords: ["agent-communication", "text-parts", "validator", "claimsWait"]
---

# Every path must flatten message text the same way

The validator joined a message's text parts with `""` while the v2 nudge and the Claude Code transcript builder both join with `"\n"`. For a message whose marker sits in its own part — `["Waiting on the build.", "[WAITING_FOR_PTY]"]` — the glued form puts the marker mid-line, so the validator saw no terminal marker and exited 0 while the nudge saw a claim. One message was a claim on one path and not on the other.

## Rule

The join is `"\n"` everywhere: `jq` in `agent-communication.mcp.sh`, `wait-nudge`'s `textParts(...).join("\n")`, and `claudecode-idle.py`'s `"\n".join(texts)`. `claimsWait()` in `lib/idle.ts` is the single reader of the claim rule — the marker leading the last non-empty line — and the validator gates its wait branch on `TERMINAL_MARKER == WAITING_FOR_PTY` rather than on a substring, so a marker merely quoted in prose is not a claim.
