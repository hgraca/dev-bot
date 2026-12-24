---
date: 2026-12-24
keywords: ["refactor", "ci", "engines", "slice-weights"]
aliases: ["refactor e2e skip in CI", "provision-engines job"]
---

# Refactor e2e tests skip silently until their engine is provisioned

The refactor module's e2e tests gate on `_ts_e2e_ready` / `_py_e2e_ready` / `_e2e_ready`, which need
the language engines under `storage/refactor/{ts,py,rector}`. CI never provisioned them, so every
refactor e2e test skipped — hiding a ts-morph apply regression, ts fixtures reformatted 2→4 spaces
by `8f7bbddd`, and two stale PHP move-class assertions. CI now runs a `provision-engines` job
before `test-slice` that installs all three engines once (versions pinned in the plugins,
`pip --upgrade --target` for rope) and caches `storage/refactor` under a `hashFiles` of the plugin
scripts; slices restore the cache and a provisioning or `doctor` failure fails the gate. Provisioning
per slice instead made parallel `composer` installs hit GitHub HTTP 429.

Because the slice weight table was measured while the e2e tests skipped, it under-counted those
files: once the engines ran, slices took 120–210 s and the budget moved 210 → 260 s. Refresh the
table with `bin/measure-slice-weights.sh <run-id>` from a run that actually executed them.
