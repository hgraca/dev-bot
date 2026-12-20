---
date: 2026-12-20
keywords: ["playwright", "waitForURL", "waitForFunction", "csp", "expect.poll"]
aliases: ["waitForURL timeout load event", "waitForFunction refused unsafe-eval"]
trigger-on: ["playwright-waitforurl-timeout", "playwright-csp-waitforfunction"]
---

## Playwright: `waitForURL` waits for `load` by default, and `waitForFunction` is blocked by CSP

`page.waitForURL(url, { timeout })` defaults to `waitUntil: 'load'`: a page whose URL is already
correct still times out when slow assets delay the load event — pass
`{ waitUntil: 'domcontentloaded' }` (with a generous timeout) for server-rendered forms, especially
in popups. And `page.waitForFunction` injects a script that a CSP `script-src` without
`'unsafe-eval'` refuses (`EvalError: Refused to evaluate a string as JavaScript`); poll from Node
with `expect.poll(() => page.title())` (or `toHaveTitle`) instead — `page.evaluate` goes through the
protocol and is not blocked.
