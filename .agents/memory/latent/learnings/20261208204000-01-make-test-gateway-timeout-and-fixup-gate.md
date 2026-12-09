---
date: 2026-12-08
keywords: ["make-test", "mcp-gateway", "tools-list", "ci-gate"]
aliases: ["local suite red", "no-fixup gate"]
---

# `make test` is red locally on the MCP gateway test, and `test` fails with `no-fixup`

## The gateway test is a pre-existing local failure

`src/_shared/tests/mcp_gateway_tests.bats` → "running gateways answer a real initialize and list
their tools" fails inside a full local `make test` (three runs in a row, 2026-12-08) while the same
file passes when run alone. Measured cause: `_mcp_call` caps at `--max-time 15`, and a **cold**
`tools/list` on the `codebase-memory` gateway takes ~44 s (23 ms for `initialize`, then 44 s for the
list). Under eight BATS workers the call always exceeds the cap. It is not caused by the branch: it
reproduces identically on a clean `origin/main` worktree.

Cheap attribution before calling any gate failure environmental: run the same suite once on a
worktree cut from `origin/main` and compare the failing test.

## `test` is red whenever `no-fixup` is

`.github/workflows/ci.yml` defines `test` as `needs: [test-slice, no-fixup]` with `if: always()`, so
the required check fails while the branch carries `fixup!` commits. That is by design — the fold
happens before merge and the squashed push re-runs it. Do not "fix" it mid-loop; all three slices and
`lint` can be green while `test` is red. Read the gate once after the squash.
