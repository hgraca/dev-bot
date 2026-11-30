---
date: 2026-11-19
keywords: ["devbot", "harness", "bats", "global-config", "vacuity"]
aliases: ["test inherits the developer harness", "DEV_BOT_GLOBAL_CONFIG in fixtures"]
---

# Tests that depend on harness selection inherit the developer's choice and run vacuously

`src/harnesses/opencode/tests/lsp_reconcile_tests.bats` failed on a machine whose global config selects `harness: opencode-v2`: `_devbot_get_disabled_modules` appends every _non-selected_ harness to the disabled set, `reset.sh` therefore printed "opencode is not the selected harness" and exited 0, and the fixtures never ran. Two tests asserted against an untouched file; the third ("leaves a user's own lsp object untouched") **passed**, because nothing touched it.

## What to know

- Harness enablement follows the root `harness` key since `d5a2c261`, and it is read from the **global** config. A project-level `{ "harness": "opencode" }` does **not** override it — verified against a hostile global config.
- So a fixture must pin the selection itself: write a throwaway config and `export DEV_BOT_GLOBAL_CONFIG=<tmp>` in `setup()` (teardown removes it and unsets). The narrower per-project form is not enough here.

## How to spot the class

Any test asserting "X is left untouched" while another path could make the subject **skip** is a candidate. Assert the skip is absent — `refute_output --partial "<the skip message>"` — so a skipped run fails the test instead of green-lighting it, and check whether any other test in the file has the same gap.
