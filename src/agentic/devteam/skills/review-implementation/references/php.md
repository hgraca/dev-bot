---
name: review-php
description: "Review checks: Read when the diff touches PHP."
---

# Php

Read when the diff touches PHP.

Numbered 1..11 within this file.

1. **Untrusted remote input (SSRF & derived-value validation)** — when code fetches or parses external URLs/metadata:

- Enforce the URL **scheme (https)** at the adapter layer, not only in request validation (async/internal paths bypass validation).
- Resolve and validate **all A + AAAA records** are public (private/loopback/link-local/reserved) **before** connecting; pin the validated address for the request and **disable redirects** (or validate every hop). DNS-rebinding defeats a resolve-then-connect check that does not pin.
- Bound the response size (write callback, not unbuffered `CURLOPT_RETURNTRANSFER`) so a streaming endpoint cannot exhaust memory.
- Validate every value parsed from the external document **before persisting** (format, length vs column size, scheme, count). Fail loudly rather than silently dropping/truncating trusted data.
- Verify third-party API contracts against the installed code: callback **signatures** (e.g. libcurl passes the handle first), **byte counts** vs character counts in byte-oriented APIs, option value formats (e.g. IPv6 literals must be bracketed in `CURLOPT_RESOLVE`).

2. **Static Analysis Baseline Hygiene** — when a PHP static-analysis baseline file (`phparkitect.baseline.json`, `phpstan-baseline.neon`, or similar) is modified:

- Any new entry added is BLOCKER — architecture rule states baselines must not grow (see ARCHITECTURE.md "Do not add issues to static analysis tools baselines").
- Accept only removals. Require developer to fix violation or update architectural rule instead.

3. **`@phpstan-ignore` and Type-Masking** — when `@phpstan-ignore` or `@phpstan-ignore-next-line` comment added or already present on modified code:

- Identify what error suppressed and whether indicates genuine type mismatch rather than PHPStan false positive.
- Under `strict_types=1`, passing `string` where `int` declared raises `TypeError` at runtime. Eloquent commonly returns numeric strings for integer columns when attribute lacks cast. Callback typed as `fn (int $id)` applied to plucked integer column is unsafe without cast — flag as WARNING and suggest `fn (string|int $id): T => new T((int) $id)`.
- `@phpstan-ignore` that hides real type mismatch rather than PHPStan false positive is WARNING, not acceptable suppression.
- **Do NOT declare an existing `@phpstan-ignore` dead without verification.** Inspect the _installed_ vendor stubs for the suppressed call (`@param`/`@psalm-param`/`@phpstan-param` constraints) and run PHPStan with the referenced dependency actually installed. A suppression satisfying a stub-level constraint stricter than the raw PHP signature (e.g. `non-empty-string`, enum-like unions such as `0|1|2|3|4`) is a REAL suppression — proposing its removal without that verification is a false finding.
- An `argument.type` error surfacing only when a dependency is missing (`class.notFound`) does NOT prove an annotation is dead — it proves the dependency was never installed.

4. **Extension Dependency Guards** — when test uses functions from optional PHP extensions (`pcntl_*`, `posix_*`, `rdkafka_*`, `imagick_*`, etc.):

- Verify that `extension_loaded()` checks cover **all** required extensions, not just primary one. Test using both `pcntl_signal()` and `posix_kill()` must guard both `pcntl` and `posix` — flag missing guard as WARNING.
- Check for functions from secondary extensions easy to miss (e.g. `posix_kill`/`posix_getpid` alongside `pcntl_signal`).

5. **Global State Restoration** — when test modifies global PHP process state (`pcntl_async_signals()`, `pcntl_signal()`, `ini_set()`, `putenv()`, `date_default_timezone_set()`, `error_reporting()`, or similar):

- Verify test captures previous value before modifying and restores in `finally` block.
- Bare restore at end of method body (not wrapped in `finally`) is WARNING — if test fails or throws, restore skipped and subsequent tests run with polluted global state.

6. **tearDown Lifecycle Safety** — when `tearDown()` or `tearDownAfterClass()` method performs multiple cleanup steps (e.g. calls external teardown, restores handler stacks, calls `parent::tearDown()`):

- Verify steps wrapped in nested `try/finally` blocks so every cleanup step runs even if earlier one throws.
- `parent::tearDown()` must be in innermost `finally` to guarantee PHPUnit's own cleanup always executes.
- `tearDown()` that calls external method (framework factory, application kernel, etc.) before other cleanup without `try/finally` is WARNING — if external call throws, remaining cleanup skipped and corrupted state cascades into subsequent tests.

7. **PSR-3 Exception Logging** — when `catch` block logs via PSR-3 logger method (`->warning()`, `->error()`, `->critical()`, `->alert()`, `->emergency()`):

- Verify context array includes `'exception' => $catchVariable`. PSR-3 spec reserves `'exception'` key so log handlers can extract full stack trace — without it, only message string captured.
- Missing exception object in `->warning()` or `->error()` call inside catch block is WARNING.
- Catch block that logs `$e->getMessage()` but omits `'exception' => $e` is most common pattern to flag.

8. **Error Suppression Operator** — when `@` operator used on any function or method call:

- Flag as WARNING — `@` operator suppresses all PHP errors indiscriminately, hiding potentially important warnings and making debugging difficult.
- Require targeted `set_error_handler`/`restore_error_handler` pair in `try/finally` block instead, so only expected warnings suppressed and unexpected ones remain observable.
- Only acceptable use of `@` is on trivially safe operations where failure immediately checked (e.g. `@unlink()` followed by existence check).

9. **Assumed third-party security defaults** — when a change relies on a security property of a third-party library (signature requirements, validation guarantees, atomic single-use operations):

- Verify the library's actual defaults in the installed vendor code and flag properties that are **assumed but not explicitly set**. Example: onelogin/php-saml `strict => true` does NOT imply `wantAssertionsSigned` (defaults false) — a signed response carrying an unsigned assertion is accepted unless the setting is explicit.
- The same principle applies to any security-relevant library knob the change depends on: check the default, set it explicitly, and say so.

10. **Credentials hashed before persistence** — for every path that writes a password or credential (provisioning services, factories, seeders, imports):

- Verify the value is hashed (`Hash::make`, bcrypt, etc.) before storage. A generated credential (`Str::random(...)`) passed raw to a model constructor or repository is stored as plaintext — flag as BLOCKER even when the password is unusable (e.g. SAML-provisioned users excluded from password login).

11. **A cast normalises, so a parsed string is not its value** — when an identifier, amount or date
    is extracted from a string and then cast:

- `(int)`/`(float)` accept non-canonical input: `000001` becomes `1`, and a value past the
  integer range saturates to `PHP_INT_MAX`. A regex that bounds the shape (`\d+`) does not bound
  the value, so `prefix:000001:000002` resolves a row the caller never named — a 404 turned into
  someone else's record.
- Require a canonical round-trip — `(string) (int) $digits === $digits` — or an equivalent
  check, next to the pattern itself.
- Anchor the pattern with `\z`, not `$`: `$` also matches before a trailing newline, which the
  round-trip does not catch.
- WARNING; BLOCKER on an identifier or a permission-bearing value.

12. **A parameter default hides a required input** — when a change adds a defaulted parameter (`= []`, `= null`, `= false`) to a constructor, method or function:

- Check every call site: when all of them already pass the argument, the default exists only so a future caller can omit it and silently receive the empty value — require the parameter be required and placed before the optional ones, so an omission fails at the call site instead of rendering as valid data.
- When a caller does rely on the default, name that caller and why the default is the intended behaviour there; a fallback that hides a missing input is a silent default.
- WARNING; BLOCKER when the defaulted value is emitted to a caller (a response field, an event, a stored row) and an omission renders as valid data.
