---
date: 2026-11-25
keywords: ["phpunit", "assertLessThan", "assertions", "test-readability"]
trigger-on: ["phpunit-ordering-assertion", "assert-less-than"]
---

## `assertLessThan($expected, $actual)` reads backwards and gets misread as a bug

PHPUnit's signature is `assertLessThan($expected, $actual)` and it asserts `$actual < $expected`, so `assertLessThan($prefixAt, $exactAt)` correctly expresses "exact comes before prefix" — while reading, to most people including a code reviewer, as the opposite. In one review a HIGH-severity finding claimed the two assertions were reversed and would fail; they were right and passing. The assertion is not worth defending: express ordering as one `assertSame` over the ordered slice, e.g. `assertSame([$exact->id, $prefix->id, $contains->id], array_values(array_intersect($ids, [...])))`, which cannot be read backwards, replaces the `assertIsInt` presence checks, and still fails when a row is missing from the results entirely.
