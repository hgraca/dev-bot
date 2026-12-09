---
date: 2026-12-08
keywords:
  ["agent-communication", "waitEvidenceParts", "claudecode-idle", "turn-ender"]
aliases: ["require-wait evidence", "marker claim shape"]
---

# A turn-ender's evidence has one shape, and one normaliser

## Two readers, one rule

`[WAITING_FOR_PTY]` and `[WAITING_FOR_SUBAGENT]` are judged in two places: the validator
(`tools/agent-communication.mcp.sh`, via `--require-wait`) and the v2 nudge (`lib/wait-nudge.ts`).
They must reach the same verdict on one message, or a backed claim is steered back as a false one —
which is exactly what happened while the nudge read the host's `background` list and the validator
read the message's tool parts. Both now normalise through `waitEvidenceParts`.

## The part shape

The v2 hook writes `{type:"tool", tool, status, background}` — flattened, top-level. A host's raw
part names the tool `name` and nests `state.status` / `state.input`. `waitEvidenceParts` must read
the flattened fields **first** and fall back to the nested ones: reading only `state` reports
`status: ""` and `background: false` for an already-flattened part, so an errored call reads as
successful and a backgrounded one as blocking.

## The Claude adapter wrote a shape nothing read

`tools/claudecode-idle.py` built parts as `{"state": {"status": ...}}` while the validator's jq reads
top-level `.status`. Its error check had therefore never fired — `(.status // "completed") != "error"`
always defaulted to `completed`. It now emits the flattened shape and carries `tool_result.is_error`
(matched by `tool_use_id`) into `status: "error"`.

## Non-`subagent` delegation names

Claude Code delegates through `Task` (newer builds `Agent`); the adapter lowercases them to
`task`/`agent` and lifts `run_in_background` into `background`, which `waitEvidenceParts` lifts too.
A delegation backs the claim when it is `subagent`, or `task`/`agent` with `background` true — a
blocking `task` returned before the turn ended and backs nothing.
