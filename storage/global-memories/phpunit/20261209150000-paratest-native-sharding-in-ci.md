---
date: 2026-12-09
keywords: ["phpunit", "paratest", "sharding", "github-actions", "ci"]
trigger-on: ["paratest-sharding", "ci-test-sharding"]
---

## Shard a PHPUnit suite across CI jobs with paratest's native `--shard`

paratest 7.3x ships native sharding: `vendor/bin/paratest --shard=<current>/<total> --shard-test-distribution=round-robin` divides the test files (class-level suites) across `total` shards with `$i % total === current`; `sequential` (the default) slices contiguously and `random` shuffles by a reproducible seed. Drive it from a GitHub Actions matrix (`shard: [1..N]`, `fail-fast: false`) and pass `<shard>/<total>` as an env var the Makefile forwards to paratest. A matrix renames the legs (`unit-tests (1/4)`…), so if a branch-protection required check must keep its single-job name, add a fan-in job named exactly that context (`needs: [matrix-job]`, `if: always()`) that fails unless every leg succeeded — otherwise the required context disappears and every PR blocks. Sharding only balances file counts, not runtime, so the slowest shard sets the wall clock; and it changes which files share a worker DB, which can surface latent order-dependent test-isolation leaks that a single combined run happened to mask. Verify a first green run, and watch for a shard that fails intermittently.
