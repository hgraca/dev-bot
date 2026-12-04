---
date: 2026-12-04
keywords: ["laravel", "deadlock", "savepoint", "transactions", "message-bus"]
aliases: ["SAVEPOINT trans2 does not exist", "no active transaction", "nested DB::transaction"]
trigger-on: ["laravel-nested-db-transaction", "message-bus-handler-transaction"]
---

## A nested transaction cannot survive a deadlock; Laravel pretends it can

`DB::transaction()` called while another transaction is open issues `SAVEPOINT trans2` and, on
failure, `ROLLBACK TO SAVEPOINT trans2`. A deadlock defeats that: MySQL rolls back the **whole**
transaction, not the statement. Laravel knows it (`ManagesTransactions::handleTransactionException`
comments that "on a deadlock, MySQL rolls back the entire transaction") but still decrements its
counter and throws `DeadlockException` from inside a `try { } catch (Throwable) { }` that swallows
the failed savepoint rollback. Observable chain: `1213` on the statement, then `1305 SAVEPOINT
trans2 does not exist`, then `PDO::commit` failing with "There is no active transaction".

The damage is not the exception — it is what follows it. Any code that catches it and continues is
writing on a connection that has dropped to autocommit: each `save()` commits on its own, so the
handler "half-commits", and only the outer commit fails. A broad `catch (Throwable) { report(); }`
around the write therefore turns a recoverable deadlock into silent partial state plus a retry.

Rules that follow:

- A service called by a command handler must not open its own transaction — the handler already owns
  one. Adding a savepoint buys no isolation and destroys error legibility.
- Never swallow an exception inside a transaction: either it rolls back the transaction or it does
  not, and the caller must be able to tell which.
- Order statements so a mid-way failure loses the least (write first, delete stale rows last).
- Retrying is the caller's job: at the outermost level, a deadlock leaves the transaction dead, so
  the retry must restart the whole unit of work (a queue job), not the statement.
