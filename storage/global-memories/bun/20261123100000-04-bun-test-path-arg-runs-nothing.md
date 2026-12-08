---
date: 2026-11-23
keywords: ["bun", "bun test", "path argument", "silent no-op"]
aliases: ["bun test runs zero tests", "bun test file argument"]
trigger-on: ["bun-test-invocation"]
---

## `bun test <path>` can exit 1 and run zero tests on bun 1.4.0

On bun 1.4.0, `bun test src/harnesses/opencode-v2/` and `bun test src/harnesses/opencode-v2/on-hooks-utils.test.ts` both printed only the `bun test v1.4.0` banner and exited 1 — no test names, no failure detail, nothing on stderr. The same files run 76/76 green with `cd <package dir> && bun test`. A trivial `bun test` in a temp directory worked, so the binary is fine; the positional path form is what breaks. Consequence: a gate script that runs `bun test src/` from the repo root can report a failure (or worse, be read as "no tests") while exercising nothing — verify any new bun-based gate by asserting on the printed `N pass` count, not on the exit code alone, and run it from the package directory. CI pins bun 1.3.13 while developer machines may be on 1.4.x, so a gate green in CI can behave differently locally for the same command.
