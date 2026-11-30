#!/usr/bin/env bash
# =============================================================================
# src/_shared/fail_rows.sh — which rows of an audit report are findings.
#
# The audit gate reads a report and counts the rows a reader would act on. Two
# shapes are findings: a summary-table row whose STATUS cell is a failure, and a
# heading or bold line that states one.
#
# Anchored on purpose. A cell or heading that merely mentions the word — the
# healthcheck table's `FailingStreak: 0`, the report's own `## Failures and
# notes` section — is prose about failures, not a failure, and counting it made
# a clean round read as one FAIL row (2026-11-30, both rounds).
#
# Sourced by tests/test-project/full-audit.sh; pinned by
# src/_shared/tests/fail_rows_tests.bats.
# =============================================================================

# _fail_rows <report> — print "<line>: <row>" for every finding, nothing else.
_fail_rows() {
  awk -F'|' '
    # A status is a FAIL token anywhere in the cell: `PASS + FAIL-1` is a
    # finding, and so is `**FAIL (1)**`, `` `FAIL` `` or `❌ FAIL`. The token
    # must stand as a WORD — `FailingStreak: 0` and `no FAILs` are prose about
    # failures, and counting either made a clean round read red (2026-11-30,
    # both rounds).
    /^[[:space:]]*\|/ && NF >= 3 {
      if (toupper($3) ~ /(^|[^A-Z0-9])FAIL(ED|URE|-[0-9]+)?([^A-Z0-9]|$)/) print NR": "$0
    }
    # A heading states a failure only when FAIL stands as its own word.
    /^#{1,6}[[:space:]]/ {
      if (toupper($0) ~ /(^|[^A-Z])FAIL([^A-Z]|$)/) print NR": "$0
    }
    # A bold line states a failure only when FAIL is a word there too:
    # `**FAIL** the reconciler never ran` counts, `**FAILs** were seen` does not.
    toupper($0) ~ /^\*\*FAIL(ED|URE|-[0-9]+)?([^A-Z0-9]|$)/ { print NR": "$0 }
  ' "$1" 2>/dev/null
}
