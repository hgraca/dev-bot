---
date: 2026-12-11
keywords: ["testing", "bats", "harness", "hermetic"]
aliases: ["test inherits the developer config", "pin the runtime config", "passes in CI fails locally"]
---

# A suite that reads the developer's runtime config must pin the value it asserts

`devbot init scaffolds a project directory from the test template` copied the developer's real `.devbot.global.jsonc` into a temp file, ran `init` against it, and then asserted opencode's `plugin`, `agent` and `permission` keys. With `"harness": "opencode-v2"` selected, `init` scaffolds genuinely different wiring, so the suite failed on that machine and passed on CI — whose dist config happens to say `opencode`. Both the machine and CI were right; the test was asserting a scaffold it had never chosen.

The rule: when a test consumes a machine-local config, pin every setting its assertions depend on and keep the rest of the copy intact. Here `_pin_harness` rewrites `harness` to `opencode` through `src/_shared/set_jsonc_key.py` (comment-preserving, `UNCHANGED` when equal) so the module-level coverage does not change.

The same trap reappears inside the test's own fixture: replacing a config file wholesale with `{"modules":{}}` silently drops the `devbot_dir` and `workspace.workflow` pins that keep resolution off the global config, and the suite then fails for an unrelated reason on a developer whose global `workflow` is `trunk`. Merge the keys into the fixture instead of overwriting the file.
