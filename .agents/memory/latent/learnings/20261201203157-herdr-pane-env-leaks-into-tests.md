---
date: 2026-12-01
keywords: ["herdr", "tests", "HERDR_BIN_PATH", "environment", "bats"]
aliases: ["tests see herdr installed on every machine", "ambient herdr env"]
---

# A herdr pane's environment leaks into the test suite

Sessions here usually run inside herdr, which exports `HERDR_BIN_PATH` (and `HERDR_ENV` /
`HERDR_PANE_ID`) into every shell it starts — including the harness, so including `make test`. Any
test that assumes herdr is **absent** therefore fails for a reason that has nothing to do with the
code: once presence honours `HERDR_BIN_PATH`, `_herdr_installed` answers true for the host's
`~/.local/bin/herdr`, the module's install branch takes its "already installed" skip, the curl stub is
never called, and an assertion on `curl.calls` fails with `cat: …/curl.calls: No such file`.

The suites that own this decision pin or unset the variables themselves: `src/tools/herdr/tests/`
does `unset HERDR_BIN_PATH` in `setup` next to its deterministic `PATH`, and the boot suites set
`HERDR_BIN_PATH` (and `HERDR_INSTALL_DIR`) to sandbox paths. Masking `PATH` alone is not enough.
