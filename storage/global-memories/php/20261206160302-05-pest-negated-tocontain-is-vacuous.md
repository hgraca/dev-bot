---
date: 2026-12-06
keywords: ["php", "pest", "topointain", "assertion", "expectation"]
aliases: ["pest negation vacuous", "not->toContain message"]
---

## In Pest, `not->toContain($needle, 'message')` is a vacuous assertion

`toContain(mixed ...$needles)` asserts every argument, and `OppositeExpectation::__call()` treats the negation as satisfied when **any** one assertion throws (`vendor/pestphp/pest/src/Expectations/OppositeExpectation.php`). Passing a human message as a second argument therefore satisfies the negation because that message never appears in the haystack — the real needle is never checked, and the test looks like it covers the behaviour and covers nothing. Use `expect(str_contains($haystack, $needle))->toBeFalse('message')`: a single boolean assertion that carries the message and fails when the needle is present.
