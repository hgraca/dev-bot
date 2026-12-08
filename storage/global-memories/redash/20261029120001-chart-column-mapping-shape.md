---
date: 2026-10-29
keywords: ["redash", "visualization", "chart", "columnMapping", "pie"]
aliases: ["redash chart not rendering", "axis chart instead of pie", "globalSeriesType ignored"]
trigger-on: ["redash-create-visualization", "redash-chart-config"]
---

## Redash chart config has two traps: columnMapping direction, and no PIE type

`columnMapping` maps column name to role, not the other way round: `{"Band": "x", "Bookings": "y"}`. The intuitive `{"x": "Band", "y": "Bookings"}` is accepted by the API and stored, but the chart then renders as an empty axis plot with no data. Second trap: `PIE` is not a visualization type. The docs list "Chart — Line, Bar, Area, Pie, Scatter" as one type, so a pie is `type: "CHART"` with `globalSeriesType: "pie"`; creating a visualization with `type: "PIE"` crashes the dashboard client on render. Because the visualisation/widget endpoints are undocumented and do not validate, the reliable route for charts is the Redash visualization editor, which writes a correct config you can then attach by widget. Do not add a widget for a query that has never been executed: an empty `latest_query_data_id` leaves parameter dropdowns and charts blank.
