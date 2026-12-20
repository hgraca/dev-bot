---
date: 2026-12-18
keywords: ["csp", "static-analysis", "origin-scan", "javascript"]
---

## Static CSP origin-scan extraction traps

When extracting origins from source text to diff against a CSP allow-list: a `${...}` interpolation directly after a static host (`https://api.example.com${path}`) must terminate the authority match or the real host is skipped; `\/`-escaped URLs (`https:\/\/host`) need their own pattern — globally unescaping `\/` turns regex literals such as `/\/availability\//` into protocol-relative `//availability` false origins; URLs may carry userinfo (DSNs such as `https://key@sentry.io/1`) so strip everything before `@`; a trailing backslash before a closing quote must end the match; protocol-relative matching must require a dot or `localhost` in the host so `//comment` and pug `//-` are not read as origins; `{placeholder}` template hosts normalise to `*` labels, but only leading `*.` is valid in a CSP source expression. When parsing a CSP built as a JS string-literal array: reject identifiers except a `nonce` in its `'nonce-` position, reject conditionals whose branches are not string literals, and honour comments containing apostrophes. A text scan cannot see runtime/API-driven origins — pair it with report-only/violation telemetry.
