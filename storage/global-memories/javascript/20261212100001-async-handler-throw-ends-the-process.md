---
date: 2026-12-12
keywords: ["javascript", "decodeURIComponent", "unhandledRejection", "node", "http"]
trigger-on: ["node-async-request-handler", "urldecode-user-path"]
---

## A throw inside an async request handler ends the process

`http.createServer(async (req, res) => …)` turns any throw inside that function into a rejected
promise that nothing awaits — a `JSON.parse` on a bad body, a `decodeURIComponent` on a path that is
not valid percent-encoding. Since Node 15 the default `--unhandled-rejections=throw` re-raises that
rejection as an uncaught exception, so the process exits. A server that answers for several hosts
takes every one of them down on a single crafted request, and the failure is silent: no response, no
4xx, just a closed connection and a restart.

Guard the one call that can throw — `try { decodeURIComponent(path) } catch { return null }` and let
the caller answer its ordinary 404 — or install `process.on('unhandledRejection')`/`server.on('clientError')`.
The guard is better: it converts the request into the answer it should have received, instead of
trading a crash for an opaque 500. Measured on Node 24 against an unguarded handler, `GET /%E0%A4%A`
was a `000` and a dead process; behind a proxy that validates the escape it is unreachable, which is
why the defect survives until something in-cluster (or a future proxy change) sends one.
