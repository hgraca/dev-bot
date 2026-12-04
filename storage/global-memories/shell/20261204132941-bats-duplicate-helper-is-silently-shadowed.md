---
date: 2026-12-04
keywords: ["shell", "bats", "stub", "function", "shadowing"]
aliases: ["duplicate function definition", "stub never runs", "last definition wins"]
trigger-on: ["bats-test-stub", "shell-function-shadowing"]
---

## A second definition of a helper in a `.bats` file is dead code — grep before adding a stub

Bash keeps the **last** definition of a function it sources, and a `.bats` file is sourced top to bottom as one script, so a stub added near the top is silently replaced by an identical stub further down — no error, no warning, and the tests still pass. It bites when a helper is added to a sandbox that already defines it: GET-E/dev-bot PR #282 added `_devbot_get_shared_disabled_modules` at `up_is_up_tests.bats:87` while the file already defined it at `:123`, so the new block could never run, and a future edit to it (the one carrying the explanatory comment) would do nothing. Deleting all three of the PR's added stubs left the suites green (89/89), which is the proof they were unreachable. Before adding a stub or helper to a `.bats` file, `grep -n '^<name>()' <file>` and extend the existing one instead; deleting a stub you added is only safe once a suite run proves nothing needed it.
