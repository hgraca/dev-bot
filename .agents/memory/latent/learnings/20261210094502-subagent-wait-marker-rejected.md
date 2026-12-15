---
date: 2026-12-10
keywords: ["agent-communication", "waiting-for-subagent", "hook", "subagent"]
aliases: ["subagent wait rejected", "marker false positive"]
---

# The subagent wait marker is rejected once the delegation is a turn behind

## What happened

`[WAITING_FOR_SUBAGENT]` was rejected twice in one session by the agent-communication validator, both
times after a `subagent` call had been made and the child was still running:

- once in the same message as the delegation (the child's result had not arrived);
- once in the message that reported a background result, with the child's sessionID already known.

The rejection text is `claims a delegation, but this message delegated nothing`, and the turn had to
be re-ended as `[PARTIAL]` to get past it.

## Why it matters

The marker is the only way to end a turn while a background delegation runs; a rejection rewrites the
end-of-turn semantics and, if the rule is enforced this way, the documented marker is unreachable for
the normal shape (delegate, end turn, be woken by the result).

## Workaround

When a turn has no new `subagent` call in it — a report just arrived, a follow-up question is being
answered — end on `[PARTIAL]` rather than `[WAITING_FOR_SUBAGENT]`. Reserve the waiting marker for a
turn whose own tool calls include the delegation, and treat a rejection as the hook's verdict rather
than retrying the same marker.

## Not investigated

Whether `background: true` / `run_in_background` on the delegation is what the validator actually
reads. A reproducer with both shapes against `tools/agent-communication.mcp.sh --require-wait` would
settle it.
