---
date: 2026-12-09
keywords: ["signoz", "all_the_times", "matchType", "lookback", "metric-alert"]
aliases: ["persistence matchType defeated", "all_the_times fires on transient", "long lookback transient"]
trigger-on: ["signoz-metric-alert-sql", "signoz-alert-persistence"]
---

## A persistence matchType cannot save a SQL alert whose lookback outlasts the blip

A metric alert's `matchType: all_the_times` over an evaluation window is only as strict as the per-step value it re-evaluates. When the query's own sample lookback is longer than the blip that set the state, the value stays above the threshold for the whole lookback after the state clears — so `all_the_times` sees a continuous breach and fires anyway. A state metric that flips for a few seconds therefore alerts for the entire lookback duration, and a rule meant to catch a lingering condition fires on every transient (e.g. a pod parked briefly in a terminal phase during a rollout).

Fix it in the query, not the matchType. Add a guard that requires the samples to span at least the intended persistence and still be present now, e.g. `HAVING min(unix_milli) <= ($end_timestamp - <persist_secs>)*1000 AND max(unix_milli) >= ($end_timestamp - <fresh_secs>)*1000`. That fires only when the state has genuinely held, independent of how the engine steps the evaluation window. Shortening the lookback also works but trades against the no-carry-forward problem — see the sibling window-arithmetic note.
