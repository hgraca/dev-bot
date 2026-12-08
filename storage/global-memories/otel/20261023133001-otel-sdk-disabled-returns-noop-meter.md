---
date: 2026-10-23
keywords: ["otel", "opentelemetry-php", "otel_sdk_disabled", "noopmeter", "metrics"]
trigger-on: ["otel-php-metrics", "opentelemetry-metrics-testing"]
---

## OTel PHP `getMeter()` returns a NoopMeter while OTEL_SDK_DISABLED is set

`OpenTelemetry\SDK\Metrics\MeterProvider::getMeter()` checks `Sdk::isDisabled()` and returns `new NoopMeter()` — so disabling the SDK does not merely switch instrumentation off, it makes hand-built SDK meters silently useless. A test that constructs its own `MeterProvider` with an `InMemoryExporter` (the standard way to assert metric emission) records nothing and fails with an empty export while `add()` reports no error; traces are unaffected (`TracerProvider::getTracer()` has no equivalent guard), so span assertions keep passing and mask the difference.

This bites whenever the test environment disables telemetry — Laravel's `.env.phpunit` commonly sets `OTEL_SDK_DISABLED=true`, and the dev container exports it for the whole process. `Sdk::isDisabled()` resolves through `Configuration` on every call, and the resolver reads `$_SERVER`/`$_ENV`/`getenv` live, so a test can flip it for its duration: set all three to `false` in `setUp()` (after `parent::setUp()`, which boots the app and loads `.env.phpunit`) and restore the original value in `tearDown()`. A trait around this makes the metrics tests honest; without it a "0 datapoints" failure looks like a bug in the code under test.
