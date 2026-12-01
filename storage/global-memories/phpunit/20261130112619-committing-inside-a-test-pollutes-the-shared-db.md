---
date: 2026-11-30
keywords: ["phpunit", "databasetransactions", "aftercommit", "fixtures", "ci"]
trigger-on: ["test-commits-transaction", "aftercommit-test", "shared-test-database"]
---

## A test that commits to exercise afterCommit writes into every later test

Proving `DB::afterCommit` behaviour needs a real commit, and the obvious way — `DB::commit()` inside the test — closes the transaction `DatabaseTransactions` opened, so the fixture rows are **persisted** and outlive the test. Teardown then rolls back an empty transaction and nothing cleans up. In a suite where all tests share one database (paratest shards included), the leftovers break neighbours that count rows: a trip created by an afterCommit test made an unrelated CLI test report `Processed: 2` instead of `1`, red in CI while passing in isolation. Fix: delete exactly what you committed in a `finally` via the query builder (`DB::table('trip_prices')->where('id', $id)->delete()`) to bypass model events, and re-open a transaction (`DB::beginTransaction()`) so the harness's teardown still has something to roll back. Verify by running your test and the row-counting neighbour back-to-back in the same database.
