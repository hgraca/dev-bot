---
date: 2026-11-29
keywords: ["bats", "module-memory", "k8s", "assertions"]
aliases: ["doc-only PR turns slice 2 red", "tests pin the memory headline"]
---

# Module-memory tests pin verbatim sentences, so rewording the doc breaks them

`src/agentic/k8s/tests/kubectl_memory_tests.bats` asserts on the **rendered** module memory — `<project>/<devbot_dir>/memory/active/modules/k8s.md`, a plain `cp` of `src/agentic/k8s/k8s.md` done by `_write_memory` in `init.sh` — and it does so by substring. Three of its eight tests pin the file's headline sentence verbatim (`NEVER run \`kubectl\` in any shell`).

The consequence is a doc change that reddens a pull request with no test file in it: `docs/k8s-access-rule` rewrote that headline to `Never type \`kubectl\` (or \`k\`) in a shell`, and slice 2 failed on three assertions naming a string the author never saw. The same shape applies to any module whose always-on memory text a test quotes.

Two ways out, and the choice is deliberate:

- repoint the assertions at the new wording (what the fix did) — cheapest, keeps the verbatim pin, and breaks again on the next rewording;
- assert a stable marker instead (`Never type` together with `kubectl`, or a heading the file will not lose) — decouples the test from prose.

Before treating a module `*.md` edit as docs-only, grep its `tests/` for a fragment of the text being changed.
