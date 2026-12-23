---
date: 2026-12-23
keywords: ["otel", "opentelemetry-php", "observable-gauge", "metrics", "shutdown"]
aliases: ["pull gauge double export", "gauge collected twice", "weakened observe callback"]
trigger-on: ["otel-observable-gauge", "otel-metrics-export", "observable-callback"]
---

## An OTel PHP observable gauge is exported twice per process, and bound observe() callbacks are dropped

The OTel PHP SDK collects observable (pull) gauges on every collect, and one short-lived export process collects twice: on the explicit `MeterProvider::forceFlush()` and again when the SDK's shutdown handler calls `MeterProvider::shutdown()` — `ExportingReader::shutdown()` runs `doCollect()`, re-invoking every observable callback and exporting a second datapoint for the same gauge. The two batches can receive different collector enrichment, turning one snapshot into two resource fingerprints, and a `sum` across series then double-counts it; adding a stable `service.instance.id` cannot merge them because the fingerprint includes the pod/host attributes the SDK detectors and the collector's k8sattributes add. Guard the callback to observe only on its first collection — and set the flag after the loop so a throwing read leaves the gauge observable for a retry. Keep the callback an unbound `static function`: `observe()` weakens a callback bound to an object to a weak reference, so an inline invokable object is detached the moment the call returns and the gauge silently exports nothing.
