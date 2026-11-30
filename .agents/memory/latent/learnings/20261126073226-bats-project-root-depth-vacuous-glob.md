---
date: 2026-11-26
keywords: ["bats", "tests", "glob", "vacuous"]
---

# A BATS file's PROJECT_ROOT depth decides whether its scan checks anything

## The trap

`PROJECT_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../.." && pwd)"` resolves to the repo root only from `src/_shared/tests/`. A suite one level deeper — `src/agentic/devteam/tests/` — needs `../../../..`. With one `..` short, `PROJECT_ROOT` points at `src/`, every glob under it matches nothing, and each `while read … < <(_scan)` loop iterates zero times. The tests pass. They assert nothing.

## The fix

Copy the `shell-strategy_tests.bats` shape: pair every scan with a guard test that asserts the scan produced rows, and make it an **exact** comparison against the real count (`ls -1 src/agentic/*/agents/*.md | wc -l`), not `>= N`. An exact count also catches a reader that starts and then dies part-way — `IndexError` on a malformed file truncates the stream, and a non-zero floor lets the truncated remainder through.

## Prove the guard can fail

A guard nobody has seen fail is a guess. Mutate the fixture — drop a block, reword one bullet, insert an unrelated heading — and confirm each test names the offending file. Every defect the reviewer found in this session's new suite was of that class: assertions structurally incapable of failing, including one where a missing block hashed to `-` and slipped past a distinct-hash check.
