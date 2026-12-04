---
date: 2026-12-04
keywords: ["phpunit", "transactionLevel", "transactions", "test-harness"]
aliases: ["assert transaction level", "guard is untestable", "RefreshDatabase supplies the transaction"]
trigger-on: ["phpunit-transaction-level-assertion"]
---

## A transaction-level assertion proves nothing when the harness supplies the transaction

`assertTrue(DB::transactionLevel() > 0)` inside a DB-backed test always passes, because every Laravel
test trait supplies a transaction (`RefreshDatabase`, `DatabaseTransactions`, or a `beginTransaction()`
in `setUp`). A test built on it cannot tell "the production path opens a transaction" from "the
harness did", and it will happily certify a guard that throws in production.

What is testable, and what to assert instead:

- that the code does **not change** the level — capture `DB::transactionLevel()` before the call and
  compare after, or listen with `DB::listen()` and assert every statement ran at the caller's level.
- that no statement of a kind is issued at all — `DB::listen()` inspecting `$query->sql` (a smoke test
  for "no locking statement before the insert" style constraints).
- the negative case explicitly: `DB::rollBack()`, assert the guard throws, re-`beginTransaction()` in
  a `finally` so teardown still has a transaction to roll back.

The corollary for reviewers: when a production bug depends on a transaction the _framework_ supplies,
cite the framework config or a trace, not a green test — a harness-supplied transaction makes the
test blind to exactly that failure.
