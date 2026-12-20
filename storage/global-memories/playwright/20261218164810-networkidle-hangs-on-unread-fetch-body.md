---
date: 2026-12-18
keywords: ["playwright", "networkidle", "fetch", "cdp"]
---

## A fetch with an unread body keeps Playwright's `networkidle` from ever firing

When a page runs `fetch(url).then((response) => { if (!response.ok) ... })` and
never consumes the response body, Chromium does not report that request as
finished in CDP. `page.waitForLoadState('networkidle')` then waits until it times
out even though every visible request has completed, and `page.goto(url,
{ waitUntil: 'networkidle' })` behaves the same way.

Either consume the body (`await response.json()` / `response.text()`) in the
page, or avoid network-idle in tests: wait for the DOM state the request paints
(such as the visible sign-in or signed-in control) instead.
