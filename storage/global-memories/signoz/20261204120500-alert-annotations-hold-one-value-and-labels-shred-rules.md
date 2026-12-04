---
date: 2026-12-04
keywords: ["signoz", "alert-annotation", "alert-label", "send-resolved", "alert-groups"]
aliases: ["one number per annotation", "label fragmentation", "false recovery message"]
---

## An alert annotation carries one number, and a time-varying label shreds the rule

A SigNoz threshold rule evaluates a single value. The annotation is fixed text with `{{$value}}`, `{{$threshold}}` and bare label names substituted (`{{$service.name}}`, not `{{$labels.service.name}}` — see the sibling note on that prefix rendering empty). Alertmanager's Slack template functions contain **no arithmetic** (`add`, `mul` are absent), so a rate cannot be derived downstream either. Consequence: if a message needs two numbers — say the total backlog and the rate of change — one of them has to give up its slot. There is no third option.

The apparent workaround — move the second number into a **label** so it renders via a template label reference — fails for a different reason. A label is a grouping key, so any value that varies over time splits one alert into several concurrent instances. Observed on a `queue.trend` label carrying `falling behind` / `catching up` / `holding steady`: within four minutes one queue held two simultaneous alert groups (fingerprints 77609895 and 45559224, values 31073 and 32922) and one of them deactivated and refired. Three distinct values is not "low cardinality" when the value *changes* — it fragments by transition, not by alphabet. The flip rate was high too: 8 of 40 minutes read a different value, because each data gap changed the classification.

`send_resolved` turns that from untidy into actively misleading. Deactivating an old group is indistinguishable from a recovery, so it emits a "Recovered" notification carrying that group's **last observed value**. Editing a recovery-enabled rule therefore produces a burst of false recoveries quoting stale numbers — one read "back below 1000 messages, now at ~30714" while the queue was at 12k and draining. Rule of thumb when triaging: a genuine recovery must quote a value under the rule's `recoveryTarget`; anything above it is an orphan group resolving.

Practical rules: one number per rule; put direction into a **second rule** if it is needed at all; expect every label edit on a `send_resolved` rule to emit false recoveries; and when a rule is being reworked repeatedly, delete and recreate it at the end rather than leaving the old groups to resolve.
