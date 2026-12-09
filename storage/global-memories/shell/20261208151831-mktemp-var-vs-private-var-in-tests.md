---
date: 2026-12-08
keywords: ["shell", "macos", "mktemp", "tests", "path"]
aliases: ["/var vs /private/var", "canonicalise test fixtures"]
---

## On macOS `mktemp -d` returns `/var/...` while `pwd -P` resolves `/private/var/...`

`/var` is a symlink to `/private/var` on macOS. `mktemp -d` hands back the unresolved spelling, while any canonicaliser — `cd … && pwd -P`, `realpath`, a `_canonical_project_path`-style helper — returns the physical one. A test that keys assertions or stubs on the raw `mktemp` path therefore never matches on a Mac while passing on Linux CI, and the failure reads as a broken assertion (empty variable, missing grep line) rather than a path mismatch. Canonicalise the fixture root once, immediately after creating it — `SANDBOX="$(cd "${SANDBOX}" && pwd -P)"` — so every path derived from it agrees with the code under test. The same trap hits a parent directory: resolving `SANDBOX` also fixes every child path built from it.
