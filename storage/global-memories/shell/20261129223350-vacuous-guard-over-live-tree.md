---
date: 2026-11-29
keywords: ["bats", "guard test", "vacuous", "fixture", "scan"]
aliases: ["empty set guard", "test proves nothing", "scanner fixture"]
---

# A guard that scans the repo goes vacuous when the repo stops holding the case

`src/_shared/tests/shell-strategy_tests.bats` derives "which agents are shell-capable" from each agent's frontmatter and guarded two properties: every shell-capable agent loads `devbot:shell-strategy`, and every bash-denied agent also denies the `pty_*` tools. Both read the live tree, so when commit `2dae39d0` removed every `permission.bash: deny` block, both kept passing while iterating an empty set — the suite was green and checked nothing.

The fix is to make the scanner's root a parameter (`_agents() { python3 - "${1:-$PROJECT_ROOT}" ... }`) and prove the classifier on a `BATS_TEST_TMPDIR` fixture tree containing one positive and one negative case; keep the live-tree run beside it for real agents. Same shape applies to any test that greps or globs production files to assert a property: the moment the corpus loses the guarded case, the assertion is satisfied by zero iterations. A count assertion (`denied >= 1`) is a warning sign, not a guard — it fails for a policy change rather than a broken classifier.
