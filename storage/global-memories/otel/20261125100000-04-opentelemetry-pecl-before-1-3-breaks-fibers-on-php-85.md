---
date: 2026-11-25
keywords: ["otel", "opentelemetry", "pecl", "php 8.5", "fiber"]
aliases: ["Access to not initialized OpenTelemetry context in fiber", "FiberBoundContextStorage"]
trigger-on: ["php-85-upgrade", "opentelemetry-extension"]
---

## The opentelemetry PECL extension before 1.3.0 breaks fibers on PHP 8.5

PHP 8.5 support in the `opentelemetry` PECL extension starts at 1.3.0; with 1.2.1 on PHP 8.5, long runs that touch fibers die with `Access to not initialized OpenTelemetry context in fiber (id: N), automatic forking not supported` from `open-telemetry/context/FiberBoundContextStorage.php`, surfacing as Rector "Child process error" or random worker crashes. Running the same command without the extension loaded (a `PHP_INI_SCAN_DIR` without its ini) passes, which isolates it. Use 1.5.0 or later (also brings memory-safety and JIT fixes); it still supports PHP 8.4, so bump it together with the other PECL pins before switching the runtime.
