---
date: 2026-11-29
keywords: ["devbot", "harness", "harness-agnostic", "opencode", "test"]
aliases:
  [
    "tool script names a harness",
    "harness-agnostic-modules test",
    "literal .opencode path in a tool",
  ]
see: ["ADRs/20260908213000-mcp-manifest-consolidation.md"]
---

# A tool script may not name a harness directory, comments included by path

`src/_shared/tests/harness-agnostic-modules_tests.bats` scans every `src/agentic/*` and `src/tools/*` `.sh` for harness-shaped logic: a call to `_devbot_get_harness`, an `index("opencode")` comparison, or — the one that catches you — any **non-comment** line containing `.opencode/` or `.claude/`. Adding one line to a git-exclude list in `src/tools/devbot-cli/init.sh` (`"$(_devbot_harness_dir ...)/.devbot-managed-mcps"` replaced a literal `.opencode/.devbot-managed-mcps`) failed CI on a slice that had nothing else to do with the change, while the same path in a _comment_ passed, because the check strips comment lines first.

Use the resolver: `_devbot_harness_dir <project>` prints `.opencode` or `.claude` for the selected harness, and `_devbot_harness_platform` gives the CLI's own `--platform` spelling. The test's allowlist (`ALLOWED=(...)`) exists for the two files that inspect the running harness on purpose, and its second test fails when an allowlisted entry stops reporting — so an allowlist entry is a commitment, never a way past a real violation.
