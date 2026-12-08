---
date: 2026-12-07
keywords: ["signoz", "helm", "otel-collector", "pipelines", "overlay"]
aliases: ["ai processors missing", "signozspanmapper signozllmpricing", "pipeline list replaced"]
---

## `signoz-values.yaml` replaces the collector's traces pipeline list, so every install path owes the processors back

Helm replaces lists rather than merging them: the moment a values file sets `otelCollector.config.service.pipelines.traces.processors`, the chart's own entries are gone. From chart 0.143 the chart expects `signozspanmapper` and `signozllmpricing` in that list, so any path that overrides it must re-add them — the staged upgrade stops *and* a fresh install, which lands on the pinned chart in one step with no stop to carry an overlay. Symptom of missing them: nothing errors, the processors simply do not run. The drift guard is a test that asserts every install target passes the processors overlay, not just the stop list.
