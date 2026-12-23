---
date: 2026-12-03
keywords: ["kafka", "queue", "release", "unserialize"]
aliases: ["KafkaJob release no re-enqueue", "PHP_Incomplete_Class queue payload"]
trigger-on: ["<ORG>-message-bus-kafka-retry"]
---

## On the Kafka queue a job cannot be retried, and an unknown class fails inside the failure path

`KafkaJob::release()` deliberately does not re-enqueue and does not acknowledge: it leaves the offset uncommitted so the message returns on restart or rebalance. A `$tries`/`$backoff` policy therefore buys nothing on a Kafka-consumed job — it stalls the partition instead of retrying — so fail-fast, a `failed_jobs` row and a manual `queue:retry` *is* the design for this driver.

The nastier half: `EventEnvelope::$event` and `AsyncCommandEnvelope::$command` are typed promoted properties, so when the payload carries a class the consumer's image does not have, `unserialize()` in `CallQueuedHandler::getCommand()` throws `Cannot assign __PHP_Incomplete_Class to property …` — before any handler runs, and again on the failure path, so `failed()` never executes and the bus's own `…PermanentlyFailed` metric is never recorded. The rows do still reach `failed_jobs` (Laravel dispatches `JobFailed` in a `finally`), so the messages are replayable once the consumer image catches up. Check `failed_jobs` before assuming loss.
