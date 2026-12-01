---
date: 2026-11-30
keywords: ["phpunit", "fixtures", "assertions", "factories", "tests"]
trigger-on: ["vacuous-test-assertions", "factory-default-fixture"]
---

## A fixture whose defaults equal the expected value makes the assertion vacuous

`TripPriceFactory` sets every money column to the literal `0`, so tests written as `assertSame(0.0, $price->fresh()->cost)` and `assertSame($price->cost, $price->fresh()->cost)` both passed whether the code zeroed the price, skipped it, or returned immediately — three different behaviours, one green suite. The only thing a "red before the fix" run proved was that an *exception* was thrown; the value assertions never discriminated. Fix: give the fixture non-zero amounts (`['customer_sales_incl' => 120.0, ...]`) so "unchanged" and "zeroed" are distinguishable, and add a case that exercises both branches in one run (one locked row and one unlocked row on the same parent) — that variant is the one that fails if a guard is hoisted out of the loop or turned into an early `return`. Corollary for mocks: an expectation that passes because the line was never reached (a guard returned early) reads as coverage but is not; check that removing the behaviour under test actually turns the test red, including by a path you did not write the assertion for.
