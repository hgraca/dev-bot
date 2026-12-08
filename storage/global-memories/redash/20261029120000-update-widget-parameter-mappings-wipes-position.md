---
date: 2026-10-29
keywords: ["redash", "dashboard", "widget", "position", "parameterMappings"]
aliases: ["empty position", "dashboard overlap", "widget position lost"]
trigger-on: ["redash-dashboard-widget-mapping", "redash-dashboard-layout"]
---

## Redash update_widget_parameter_mappings wipes the widget position

Calling the Redash API to update a widget's `parameterMappings` replaces the whole `options` object, which silently drops `position`. The widget is left with `position: {}`, and the dashboard then either throws "It seems like we encountered an error" on load or renders widgets on top of each other. The API returns success, so nothing signals the loss. Always re-apply `update_dashboard_layout` for every widget after any parameter mapping change, and read the layout back to confirm the positions survived. Also avoid issuing two dashboard writes concurrently: a layout write racing a widget create or delete produced the same empty-position state.
