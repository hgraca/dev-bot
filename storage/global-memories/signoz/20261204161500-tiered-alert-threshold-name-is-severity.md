---
date: 2026-12-04
keywords: ["signoz", "alert rule", "threshold", "severity"]
aliases: ["multi-threshold alert", "tiered alert severity", "labels.severity injection"]
---

## A tiered alert rule names its severities through its threshold names

In a v2alpha1 `threshold_rule`, each entry of `condition.thresholds.spec[]` is a tier whose `name` becomes the alert's `severity`, and routing matches on it; a static `labels.severity` on the rule overrides every tier name, so a rule carrying more than one threshold must omit it or the whole ladder collapses to that one label. SigNoz notifies on the highest tier a series breaches, which is why one rule with three thresholds (60s notice, 300s warning, 3600s critical) pages once, at the top, while three separate rules would page at every level for the same incident. The catch when authoring through the SigNoz MCP server instead of the REST API directly: `signoz_create_alert` and `signoz_update_alert` both inject `labels.severity: warning` when the payload omits it, and inject it again on update, so a tiered rule cannot be created severity-free that way — apply the manifest with the project's own importer, which posts the file verbatim.
