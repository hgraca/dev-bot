---
date: 2026-12-08
keywords: ["devbot", "instruction-prose", "review-loop", "documentation"]
aliases: ["stale doc sentences", "mechanism widening"]
---

## Widen a mechanism and every sentence describing it silently goes stale

When a change widens a mechanism — a new marker in a status set, a second evidence source, a new host
path — the prose describing the older, narrower mechanism stays grammatically correct and becomes
false. On one branch that cost three review rounds: each round surfaced another paragraph still
saying the check handled only the old case, and each quick fix invented a new false clause because the
sentence was patched instead of re-derived. Sweep as part of the change: grep the whole tree for the
mechanism's nouns (marker name, evidence field, function name), and for each hit re-derive the
sentence from the code rather than editing the clause that reads wrong. The places that reliably hide:
a count ("the same five markers"), a table cell naming a host's data source, and a module page whose
neighbouring paragraph was updated while this one was not.
