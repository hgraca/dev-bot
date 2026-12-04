---
date: 2026-12-03
keywords: ["laravel", "expectsJson", "isJson", "content-negotiation"]
aliases: ["Accept header json", "browser fetch Accept */*", "json error response missing"]
trigger-on: ["laravel-exception-mapping", "laravel-json-response-negotiation"]
---

## `expectsJson()` is false for a browser `fetch` that sends only `Content-Type: application/json`

`Request::expectsJson()` is true only for `X-Requested-With: XMLHttpRequest` or an `Accept` header
containing `json`; a browser `fetch` with `headers: {'Content-Type': 'application/json'}` and nothing else
sends `Accept: */*`, so `expectsJson()` is **false** while `isJson()` is **true**. Any exception mapping,
validation branch or content-negotiated response keyed on `expectsJson()` therefore silently takes the
HTML/portal path for those requests — the client asked for and posts JSON, and gets an HTML error page or
a 500 instead of the structured body. Key the branch on `isJson()` (or on the route, which is tighter),
and pin it with a test that builds the request as the client does (`CONTENT_TYPE => application/json`,
`HTTP_ACCEPT => */*`) rather than with `postJson()`/`Accept: application/json`, which fabricates a header
no browser sends and passes while production fails.
