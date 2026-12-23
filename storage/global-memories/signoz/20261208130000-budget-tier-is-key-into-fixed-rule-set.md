---
date: 2026-12-08
keywords: ["signoz", "alert-threshold", "budget", "alerts"]
aliases: ["alert budget", "cpu threshold label", "high cpu usage alert"]
---

## A budget tier is a key into a fixed rule set, so an unwired value means no alert at all

SigNoz budget alerts here are one rule per tier value — `High CPU Usage (alert threshold 750m)` filters `alert_threshold.cpu = '750m'` — so the pod label `<ORG>.io/alert-threshold-cpu` selects which rule evaluates the pod. The consequence is silent: a tier with no rule matches no query and the pod is simply never evaluated, with no error and no empty chart to notice. The wired CPU tiers were `100m, 200m, 250m, 750m, 1500m, 6000m`; production ran 41 workloads on `500m` and `625m`, and every one of them had been outside CPU alerting since it was labelled — including a service peaking at 2.24 cores. Before adding or changing a tier label, grep the rule set for that exact value, and prefer moving a workload onto a wired tier over inventing one that nobody will create the rule for.
