---
date: 2026-11-27
keywords: ["gather-module-docs", "front-matter", "prettier", "docs"]
aliases: ["wrapped front matter drops capabilities", "module docs empty commands"]
---

# A wrapped front-matter list parses as empty, and no check notices

## The trap

`gather-module-docs.py` reads front matter line by line: `key: value`, with an indented block read as
one level of nesting. A capability list wrapped over several lines —

```
commands:
  [
    "gh-create-repo",
```

— yields `commands: {}` and the continuation lines are then skipped without an error, so every
declared command disappears from the module page, `/commands` and `/module-reference`. Nothing goes
red: `make lint` runs prettier at `--print-width 999`, which leaves both the inline and the wrapped
form "correct", and the suites only count pages.

## The rule

Keep capability lists inline (`commands: ["a", "b"]`), and run markdown formatting with the project's
flags — `prettier --parser markdown --print-width 999 --embedded-language-formatting off`. A bare
`prettier --write` uses its 80-column default and re-wraps the list into the silent-loss shape.
`src/agentic/docs/tests/gather-module-docs_tests.bats` now fails when a declared kind parses empty
while the module's own files carry it.
