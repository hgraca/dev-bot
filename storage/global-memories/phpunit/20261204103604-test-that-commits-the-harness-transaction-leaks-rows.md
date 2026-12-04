---
date: 2026-12-04
keywords: ["phpunit", "paratest", "database-transactions", "test-isolation"]
aliases: ["DatabaseTransactions leak", "parallel test pollution", "flaky suite different failures"]
trigger-on: ["phpunit-transaction-isolation", "paratest-shard-pollution"]
---

## A test that commits the harness transaction leaks every row its factories created

`DatabaseTransactions` rolls back only what stays inside its transaction, so a test that calls `DB::commit()` — usually to fire `afterCommit` callbacks — publishes every row created up to that point. Deleting the rows the test *names* is not enough: a factory chain also creates users, accounts, addresses and reference rows, and each of those outlives the run. Under a parallel runner each worker's database then starts polluted, so later tests fail differently on every run: seeders skip because a row already exists, count assertions read more rows than they wrote, and every one of them passes in isolation — which is what disguises it as flakiness rather than state. Confirm the direction cheaply: after a run, `SELECT COUNT(*)` in each worker database for the tables the suite expects to be empty; the leaked rows are in the worker that ran the committing test, and running that class alone reproduces it. Fix by restoring, not by naming: snapshot the committed database first, then delete exactly the rows that were not there (primary-key set difference, leaving pre-existing reference rows alone), and assert the restore against that snapshot so a factory that starts writing a new table fails loudly instead of leaking.
