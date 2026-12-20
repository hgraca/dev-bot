---
date: 2026-12-17
keywords: ["ci", "bats", "slices", "duration", "weights"]
aliases:
  ["slice weights", "slice-budget", "test-slice timings", "2-worker makespan"]
---

# CI BATS slices are balanced on CI-measured durations and a two-worker makespan

Each `test-slice` job runs on a 2-CPU runner, so `make test-bats` runs `bats --jobs 2`
(its `getconf _NPROCESSORS_ONLN` default) — a slice's wall clock is the **makespan of its
files on two workers**, not the sum of their durations. `bin/test-slices.sh` packs all
files onto `slices * 2` worker bins (LPT, heaviest first) and pairs bins into slices;
`bin/test-slice-weights.tsv` holds the per-file weights and a file absent from it falls
back to `(cases + bytes/4096) * 722` ms.

Measure the weights **on CI**, not locally: a developer machine ranks files very
differently (docker-backed suites especially: `aws_tests` 211s local vs 50s CI) and local
timings balanced the runner worse. `bin/measure-slice-weights.sh [<run-id> ...]` sums each
test's TAP `in <N>ms` from the run's `test-slice` job logs per file; pass several runs
because single-run noise is large (per-file spread p50 1.4x, p90 1.7x, max 4x — run-to-run
per-file durations swing widely) and it takes the per-file median. Duplicate test names
(when a name appears in several files) split their duration evenly across candidates.

`slice-budget` compares each slice's BATS step duration against `BUDGET_SECONDS: 180`
(ten slices, measured makespans ~128s + ~12s overhead) and `test` gates on it; slices
still see occasional 180-190s runs when the runner is ~25-30% slower, so a green run is
usually a rerun away. The CI run's duration for each slice is also in the `slice-budget`
job log (`slice N: Xs (Xms)`), and each slice job uploads `slice-ms-<n>.txt` as a
`slice-time-<n>` artifact.
