---
date: 2026-12-12
keywords: ["agent-communication", "marker", "blocked", "partial"]
aliases: ["PARTIAL retired", "a marker for leftover work absorbs everything"]
---

# A marker named for a residual state absorbs every stop

`[PARTIAL]` meant "work remains" — a state, not a cause — so it competed with both `[WAITING_FOR_PTY]` and `[WAITING_FOR_SUBAGENT]`, because a pause is also work remaining, and agents reached for it whenever a turn ended early: a spent context budget, a delegation that returned short, a genuine stall. The state was always true, so the label never told a recipient what to do, and the two precise pause markers lost to it.

Retiring it and widening `[BLOCKED]` to "cannot go on — external action needed, or budget spent" removed the choice rather than re-wording it: no marker now competes with the pause markers, and the routing decision moved off the label onto the summary written on the same line (`[BLOCKED] <what remains>` decides re-delegate versus escalate). Design a marker set by cause, one marker per decision the recipient must make; a marker named for a residual state will be over-applied, and prose cannot discipline it.
