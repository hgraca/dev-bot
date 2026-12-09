---
date: 2026-12-08
keywords: ["signoz", "signoz_query_metrics", "metric-window", "hourly-max", "spike"]
aliases: ["querying signoz metrics", "no series in signoz", "hourly peak hides spikes"]
---

## Interrogating a SigNoz metric window: string-plus-footer, future windows, and hourly maxima

Three traps cost a session a wrong diagnosis on 2026-12-08 while reading `message_bus.queue.depth`.

**The result is not JSON.** `signoz_query_metrics` returns a string whose first line is the JSON payload followed by a `[Decisions applied]` block (metricType, temporality, requestType, decision list). `JSON.parse` on the whole string throws `Unable to parse JSON string`. Slice at the first `\n`, then parse. The same call also reports `"aggregations": null` when the selection is empty — that means no data, and reads as silence rather than as an error.

**A window that reaches into the future looks like an outage.** Querying `end` beyond the current time returns points only up to now, and every series appears to stop. Reading that as "telemetry went dark at 15:45" is wrong when the wall clock _is_ 15:46. Check `date -u` before concluding a gap, and never name an outage from a window whose end is in the future.

**An hourly maximum erases a spike.** Reducing a plot to one peak per hour turned a flat ~70–100 baseline with 3–4 minute bursts to 3600 into a monotonically rising series (119 → 671 → 1978 → 3600), which reads as a growing backlog. At 1-minute resolution the same data is three short spikes an hour that drain back to baseline in four minutes. Before calling a level "growing" or "sustained", pull the shape at the metric's native resolution and look at how long the excursion lasts — a peak-per-bucket reduction answers a different question.

Related: the alerting rule's own `all_the_times` window means a burst only pages if it holds above the threshold for the whole window, so burst _duration_ is the number that matters, not burst height alone.
