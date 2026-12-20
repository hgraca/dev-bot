---
date: 2026-12-19
keywords: ["test-slices", "ci-slices", "slice-budget", "bats"]
aliases: ["SLICES_DEFAULT", "EXPECTED_SLICES", "slice 4 over budget", "move tests to a new slice"]
---

# The BATS CI slice count lives in five files, and changing it turns a test probe red

The slice partition is computed — `bin/test-slices.sh` packs the files LPT-style from `bin/test-slice-weights.tsv` across a fixed count, so slices are never listed and you cannot move a file between them by hand. To take load off a slow slice you raise the count, and the count is hard-coded in five places: `bin/test-slices.sh` (`SLICES_DEFAULT`), `.github/workflows/ci.yml` (the `slice:` matrix, `/N` in the job and step names, `EXPECTED_SLICES`), `Makefile` (`SLICES ?=` and the `1..N` help), `bin/tests/ci_slices_tests.bats` (`SLICES`, which "must match the matrix") and `README.md` prose. Doc comments in `test-slices.sh` (`default N`) and `ci_slices_tests.bats` ("everything ten times") carry the number too.

The trap: `ci_slices_tests.bats` → "an out-of-range or missing SLICE fails" probes the next number past the top (`"" 0 11 all` at ten slices). Bump to 11 and that probe must become 12, or the test fails because `SLICE=11` is now valid.

Why it matters: `slice-budget` reddens the required `test` gate whenever any slice takes over 180s, even with every test passing. The weights table under-measures current CI durations (~1.3–1.4× — e.g. 340s summed vs 248s tabled), and raising 10 → 11 slices dropped the offending slice from 189s to 111s (slowest 157s).
