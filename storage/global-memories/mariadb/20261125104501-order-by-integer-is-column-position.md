---
date: 2026-11-25
keywords: ["mariadb", "order-by", "column-position", "sql-injection-of-intent"]
trigger-on: ["mysql-order-by-expression", "order-by-constant"]
---

## A bare integer in ORDER BY is a column position, never a constant

`ORDER BY 3` does not sort by the value 3 — MySQL and MariaDB read it as "order by the third column of the select list", so a "neutral" ordering key expressed as a bare integer silently reorders rows by whatever column happens to sit at that position. This bites when a helper emits an ordering expression and returns a numeric constant for its neutral case: the UNION branches in `BookingSearchOptionRepository` select `search_value, main_display_value, secondary_display_value, group_type`, so `ORDER BY 3` sorted by `secondary_display_value` and changed which 50 rows survived the per-branch `LIMIT`. The neutral key must be a constant _expression_ — `ORDER BY NULL` is the documented MySQL idiom for "no ordering" — and a test must assert row order, not the SQL string, or the trap returns. Caught by a code reviewer reading the intent, and proven by flipping the key back to `'3'` and watching the integration test fail.
