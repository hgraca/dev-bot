---
date: 2026-12-10
keywords: ["clickhouse", "signoz", "regex", "escaping", "bash"]
aliases: ["create_table_query is one line", "extract swallows SETTINGS", "TTL regex over-captures"]
trigger-on: ["clickhouse-sql-regex", "clickhouse-create-table-query"]
---

## `create_table_query` is a single line, and bash-to-ClickHouse escaping widens a regex silently

`system.tables.create_table_query` renders the whole definition on one line, so `extract(create_table_query, 'TTL [^\n]*')` matches to the end of the query: the captured text runs on through `SETTINGS` and `COMMENT`, never equals the clause compared against it, and every table with a correct TTL looks wrong. The natural fix — a precise pattern — has to survive two escaping layers, bash double quotes and ClickHouse string literals, where `\\+` and `\(` are transformed differently by each and a wrong escape does not error, it just matches the wrong thing. Prefer constructs that need no backslash at all: `[^ ]+` for the operator, `[(]` and `[0-9]` for the parens and digits. Better still, drop regex for the checks that can: `position(q, concat(clause, ' SETTINGS'))` proves nothing follows a clause, `countSubstrings(q, 'TTL ')` counts clauses, and both are immune to quoting. Whatever the pattern, prove it against the live server in a dry run — the rendered string is not what the table DDL or the source implies.
