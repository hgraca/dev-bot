---
date: 2026-12-06
keywords: ["signoz", "alert-annotation", "notification-template", "threshold-rule"]
aliases: ["p95 shows below threshold", "notification says above but value is lower", "$value is wrong", "reReplaceAll replacement string"]
trigger-on: ["signoz-alert-annotation", "signoz-notification-channel"]
---

## A SigNoz notification renders one sampled step, not the value that tripped the rule

In a threshold rule's annotation, `{{$value}}` is the **last evaluated datapoint of one step interval**, and the state itself is decided by the whole window (`evalWindow` x `matchType`). The two disagree routinely: with `evalWindow: 5m`, `stepInterval: 60` and `matchType: all_the_times`, a firing notification can carry a value below the threshold, and an inactive or recovering transition can carry one above it (observed: `firing 4.54`, `inactive 4.54` one minute later, `inactive 2.35` against a 2s threshold). So never word a message as "{{$value}}s, above the {{$threshold}}s threshold" — it reads as a contradiction to whoever is paged. Say what each number is: "breached {{$threshold}}s (5min); last sampled: {{$value}}s (1min)".

Two follow-ons. First, `$value` arrives as a **string**, so `{{ printf "%.2f" $value }}` fails; rounding has to happen in the channel with `{{ reReplaceAll "([0-9]+\\.[0-9]{2})[0-9]*" "${1}" .Annotations.description }}` — and a hand-edited replacement of `"1"` instead of `"${1}"` turns every decimal in the message into the literal `1`, which is how "p95 wait 1s" appeared on a rule whose real sample was 4.54. That bug lives **only in the live channel**: the manifest in git looks correct, so nothing in the repo or its validators reveals it. Second, a channel that renders `.Annotations.description` unconditionally sends the _firing_ text on a recovery; branch on `.Status` and use `recovery_description`/`recovery_summary`, and put `[RECOVERY]` where the reader expects it (after the env and service brackets, not before them).
