---
date: 2026-12-04
keywords: ["laravel", "schedule:list", "phpunit", "artisan-output"]
aliases: ["schedule singleton test", "Artisan::output empty"]
---

## Testing the Laravel scheduler across environments takes two traps

`Illuminate\Console\Scheduling\Schedule` is bound as a **singleton** (`FoundationServiceProvider`), so `schedule:list` resolves the instance built on the first call: changing `$this->app['env']` and running the command again lists the old environment's schedule. Call `$this->app->forgetInstance(Schedule::class)` before each run to force `Kernel::resolveConsoleSchedule()` to rebuild it.

`Artisan::output()` returns `BufferedOutput::fetch()`, which **clears** the buffer — a second read in the same test returns `''`. Capture it into a variable once per run. The listing is a width-padded table, so assert on the class FQCN plus its expression (`'30   0  * * 3  ' . Job::class`) rather than on a hand-assembled line, and keep the assertion a `assertStringContainsString` on the captured string.
