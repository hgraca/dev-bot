---
date: 2026-12-07
keywords: ["kafka", "rdkafka", "signal", "shutdown", "php"]
aliases: ["consume() blocks SIGTERM", "poll timeout delays shutdown"]
trigger-on: ["kafka-consumer-shutdown", "rdkafka-poll"]
---

## A PHP signal handler does not run while rdkafka's consume() blocks

PHP runs a deferred signal handler only once the current C call returns, so a Consumer loop that calls `$consumer->consume(120 * 1000)` cannot act on SIGTERM or SIGQUIT for up to two minutes — even with `pcntl_async_signals(true)` and the handler correctly installed, the worker sits in the native call while its grace period expires and the container is SIGKILLed.

Two changes make a clean shutdown: poll in short slices (250–1000 ms) while keeping the configured total wait, and expose a stop flag the signal handler sets, checked between slices — `KafkaConsumer::requestStop()` plus a Laravel `WorkerInterrupted`/`WorkerStopping` listener, as message-bus 0.18.4.0 does. Measured through the app's own connection: `pop()` blocked 30.00 s with a 30 s `consumer_timeout_ms`; sliced, shutdown finished in about a second.
