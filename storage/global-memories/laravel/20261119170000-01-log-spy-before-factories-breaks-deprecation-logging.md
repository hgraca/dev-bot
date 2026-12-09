---
date: 2026-11-19
keywords: ["laravel", "Log::spy", "deprecations", "faker", "factory"]
aliases: ["Call to a member function warning() on null", "HandleExceptions handleDeprecationError"]
---

## Log::spy() before model factories fails in CI with "Call to a member function warning() on null"

When `LOG_DEPRECATIONS_CHANNEL` is active (CI, not local), Laravel's `HandleExceptions` logs every PHP deprecation through `Log::channel('deprecations')->warning(...)`. After `Log::spy()` the facade is a Mockery spy whose `channel()` returns `null`, so the first deprecation — e.g. one raised by Faker inside `AirportFactory::definition()` — crashes the test with `Error: Call to a member function warning() on null` pointing into `HandleExceptions.php`. The test passes locally where deprecations are not logged. Fix: create the factory data first and call `Log::spy()` right before the code under test (flight-service, TP-7155 PR #77, 2026-11-19).
