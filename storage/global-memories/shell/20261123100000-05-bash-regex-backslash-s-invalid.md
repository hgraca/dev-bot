---
date: 2026-11-23
keywords: ["shell", "bash", "regex", "ERE", "assert_output"]
aliases: ["backslash s does not match in bash", "\\s invalid in =~", "assert_output --regexp fails"]
trigger-on: ["bash-regex-assertion"]
---

## `\s` is not a valid escape in bash's `[[ =~ ]]` — use `[[:space:]]`

`[[ "5 |" =~ 5\s*\| ]]` is false in bash on both macOS (5.2.15) and glibc — `\s` is a Perl/GNU-grep construct, not part of POSIX ERE, which is what `[[ =~ ]]` evaluates. A bats assertion written as `assert_output --regexp '5\s*\|'` therefore fails on every platform, not merely under BSD tools; bats-assert's `--regexp` goes through `[[ =~ ]]`, so there is no grep-flavour escape hatch. Write `'5[[:space:]]*\|'` instead. Two habits stop this recurring: check an unfamiliar assertion against a literal (`[[ "x 5 |" =~ 5[[:space:]]*\| ]]`) before blaming the code under test, and when a suite is red on a machine but green in CI, suspect an escape that only one engine accepts rather than an environment difference. The failure reads as "the feature is broken" because the regex is invisible in the assertion's output — only the matched-value diff reveals it.
