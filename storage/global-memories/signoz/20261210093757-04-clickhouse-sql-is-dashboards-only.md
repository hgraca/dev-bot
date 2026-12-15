---
date: 2026-12-10
keywords: ["signoz", "clickhouse", "alert-rules", "sql", "dashboards"]
aliases: ["ClickHouse SQL alert", "alert on a ClickHouse table"]
trigger-on: ["signoz-alert-rule", "signoz-clickhouse-sql"]
---

## SigNoz runs ClickHouse SQL in dashboards only, so a table cannot back an alert rule

SigNoz documents ClickHouse queries as dashboard-only; an alert condition must be a metrics, logs or traces query against its own schema. That rules out a whole class of design: a table written outside SigNoz's metric store — a heartbeat row, a liveness marker, a reconciliation log — cannot be alerted on from inside SigNoz, no matter what it contains or how fresh it is. The usual reason to want such a table is to detect that the telemetry pipeline has stopped, and that is precisely the case where no SigNoz rule can help, because the alerting engine is downstream of the failure. Check this before designing a heartbeat: if the requirement is "tell me when SigNoz is down or blind", the check has to live outside SigNoz — a host-side cron probe of the public health endpoint posting to a chat webhook is enough.
