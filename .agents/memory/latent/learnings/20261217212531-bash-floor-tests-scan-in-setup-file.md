---
date: 2026-12-17
keywords: ["bats", "bash-floor", "tests", "performance", "setup_file"]
aliases:
  ["bash-floor_tests slow", "tracked bash script scan", "bats setup per test"]
---

# bash-floor_tests.bats was slow because its script scan ran in setup()

`src/_shared/tests/bash-floor_tests.bats` ran ~170s on CI (11.3s after the fix): `setup()`
rescanned every tracked file once **per test** (7 tests) with `head -1 "$f" | grep -qE` —
a `head` and a `grep` fork for each tracked file (~22s on the CI runner per test, 63s
locally).

Two fixes together cut it to 11.3s on CI:

- Move the scan into `setup_file()` and share the result through `${BATS_FILE_TMPDIR}`
  (file-scoped, unlike per-test `BATS_TEST_TMPDIR`), so it runs once per file.
- Replace the forks with bash builtins: iterate `git ls-files -z` with
  `IFS= read -r -d '' f`, read the first line with `first=""; IFS= read -r first <"$f" || true`
  (see the read-at-EOF note), and test the shebang with `[[ "$first" =~ ... ]]`.

All docker per-test work in that file is ~0.4-1s per test once the scan is out of `setup()`.
