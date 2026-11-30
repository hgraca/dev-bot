---
date: 2026-11-19
keywords: ["bats", "sandbox-stub", "functions.sh", "concurrency-test", "nproc"]
aliases: ["command not found in a bats sandbox", "moving a helper into functions.sh", "CI-only parallel test failure"]
---

# Moving a helper into the shared library breaks every sandbox stub

The `bin/tests/*.bats` suites isolate `bin/init.sh` by writing a fake `src/_shared/functions.sh` that defines only the helpers the script under test calls. Moving a function out of `bin/init.sh` and into `src/_shared/functions.sh` therefore turns every such stub into a `127: _helper: command not found` — and because each suite's `setup()` builds its own stub, the breakage shows up as a dozen unrelated-looking failures across files that were green a minute earlier.

Fixed by extracting the real function into each stub, the idiom already used in `bin/tests/init_or_reinit_tests.bats`:

```bash
awk '/^_default_jobs\(\) \{/,/^\}/' "${PROJECT_ROOT}/src/_shared/functions.sh" >> "${SANDBOX}/src/_shared/functions.sh"
```

The extraction cannot drift from the implementation, unlike a hand-copied stub. Before moving a helper, grep for sandbox stubs (`rg -l 'src/_shared/functions.sh" <<'`) and add the extraction to every file whose suite runs the affected script.

## A concurrency test must pin its width

Any test that asserts projects run _together_ breaks once the default fan-out width stops being "all of them": the default is derived from `nproc`, which is 16 on a developer box and 2 on a CI runner, so the test passes locally and times out on the runner waiting for a worker that was never launched. Export the width explicitly (`DEV_BOT_INIT_JOBS=3`) in the fixture, and re-run the file once with a narrow value to confirm it still holds.
