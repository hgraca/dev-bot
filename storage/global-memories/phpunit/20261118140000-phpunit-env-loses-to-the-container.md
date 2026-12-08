---
date: 2026-11-18
keywords: ["phpunit", "env", "container", "config"]
aliases: ["phpunit.xml env ignored", "force true env", "test env override"]
---

## phpunit.xml `<env>` does not beat a variable the container already exports

A `<env name="X" value="false"/>` in `phpunit.xml` only writes `$_ENV`/`$_SERVER`; when the
container also exports `X` (compose `env_file`, `docker exec -e`), Laravel's `env()` reads the
container value and the flag flips back — even with `force="true"`. It bites as a test that passes
locally and fails in CI, because CI copies `.env.example` (no `X`) while a developer's `.env` sets
it. Worse, a variable set to an **empty string** reaches `config()` as `""`, not `false`, so
`expect(config('x'))->toBeFalse()` fails while the feature is already off.

Fix: never let a test depend on the ambient environment. Set the value the test needs explicitly
(`config(['video.opener.enabled' => true])`), fake the queue/process so nothing really runs, and
assert the _behaviour_ of the default path (no row created, nothing queued) rather than the config
value. Add the key to `.env.example` and `phpunit.xml` for the real default, but treat both as
hints, not guarantees.
