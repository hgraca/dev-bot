---
date: 2026-12-07
keywords: ["signoz", "metrics", "ingestion-density", "alert-diagnosis"]
aliases: ["sparse samples", "upgrade window", "alert went inactive"]
trigger-on: ["signoz-alert-not-firing-diagnosis"]
---

## Prove metric ingestion density before calling an alert broken

A quiet alert whose underlying state is real is usually an ingestion problem, not a query problem, and per-series sample counts are the wrong instrument for finding out: a pod that was deleted or recreated stops its series, so counting samples for a few named series reports "sparse" for series that simply no longer exist. Measure totals per metric over the window instead — 118k `kube_pod_status_phase` samples in 15 minutes is healthy, a few thousand is not. Sample timestamps also skew during a SigNoz upgrade (observed 2026-12-07: phases for one pod landing 30–60 minutes out of order, alert states flickering between firing and inactive), so a diagnosis taken inside an upgrade window is worthless — wait, re-measure density, and only then decide whether the rule is wrong.
