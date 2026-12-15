---
date: 2026-12-11
keywords: ["php", "docker", "memory_limit", "fpm"]
aliases: ["Allowed memory size exhausted in a worker", "512M ceiling", "phpmemlimit build arg"]
---

## A PHP worker's memory ceiling comes from the image build arg, not the cluster

A long-lived consumer crash-looped with `Allowed memory size of 536870912 bytes exhausted`. Nothing in
the deployment explained it: the container had a memory *request* of 432Mi, no limit, and an alert
threshold of 8Gi. The ceiling was inside the image — the app's `.docker/fpm.Dockerfile` declares
`ARG phpmemlimit=512M` for its production stage and rewrites `php.ini` with it.

Two things make this trap expensive to find:

- A **dev override** (`php.overrides.ini`, typically 2048M) is mounted only in local compose, so the
  same code never hits the ceiling on a developer machine. Check the built image's
  `memory_limit` (`php -i | grep memory_limit`) before believing a pod's resources.
- The failing stack points at whatever was allocating when the limit was reached — a validator, a
  logger normalising the payload — not at the configuration that set the ceiling. Monolog's
  `Over 1000 items (…), aborting normalization` line in the same log is a symptom of a big payload
  being logged, not the cause.

Raising the build arg (e.g. `1G`, under an existing `max_memory_limit`) stops the crash, but it only
moves the ceiling: if per-message work scales with payload size, the real fix is streaming or chunked
processing, and that decision belongs in the code that consumes the payload.
