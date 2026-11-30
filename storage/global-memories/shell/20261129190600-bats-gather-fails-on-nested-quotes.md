---
date: 2026-11-29
keywords: ["shell", "bats", "gather-tests", "quoting", "tests"]
aliases: ["unexpected EOF looking for matching quote in bats", "bats file will not gather", "PROJECT_ROOT nested quotes"]
trigger-on: ["bats-test-file", "bats-setup-block"]
---

## A `.bats` file that will not gather: `unexpected EOF while looking for matching quote`

`bats` reports `not ok 1 bats-gather-tests … line N: unexpected EOF while looking for matching '"'` and no test in the file runs, even though `bash -n` on the same file is meaningless (the `@test "…" {` form is not plain bash). The observed trigger is a **setup block that combines `bats_load_library` with a nested double-quoted command substitution on one line** — the usual `PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"`. The identical line gathers fine in files that do not load the libraries, so the mechanism is a quirk of bats' gather step rather than of bash; do not spend time proving which.

Resolve it in two steps, which reads better anyway:

```bash
  local test_dir
  test_dir="$(dirname "${BATS_TEST_FILENAME}")"
  PROJECT_ROOT="$(cd "${test_dir}/../../.." && pwd)"
```

Bisect by line count to find the offender: copy the header plus one test into a temp `.bats` and grow it until `bats` stops gathering — a direct `bats -T` on the real file only ever names the last line, because the error is reported at EOF.
