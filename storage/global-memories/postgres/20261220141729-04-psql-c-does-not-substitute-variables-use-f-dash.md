---
date: 2026-12-20
keywords: ["postgres", "psql", "variable", "stdin", "cli"]
aliases: ["psql -c does not interpolate", "psql :'var' syntax error"]
trigger-on: ["psql-cli-variables", "psql-c-variable"]
---

## `psql -c` does not substitute `-v` variables — pass SQL on stdin with `-f -`

`psql -v name=value -c "SELECT :'name'"` sends the string raw and fails with
`syntax error at or near ":"`; psql's `:variable` interpolation runs only for interactive input and
scripts read from a file or stdin. Use `psql -v name=value -f - <<'SQL' … :'name' … SQL` (the
`:'name'` form quotes the value safely as a literal). The failure is error-code 1 with the value
unset — easy to mask when stderr is redirected or the output is piped into `jq`, where it reads as
an empty result.
