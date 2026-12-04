---
date: 2026-12-04
keywords: ["otel", "client.address", "laravel", "trustproxies"]
aliases: ["client.address holds the proxy ip", "span client address wrong behind a load balancer"]
trigger-on: ["otel-laravel-client-address", "laravel-trustproxies"]
---

## A Laravel server span records the proxy address, because it is tagged before middleware runs

`open-telemetry/opentelemetry-auto-laravel` hooks `Illuminate\Contracts\Http\Kernel::handle` **pre**. That point is before the global middleware pipeline, so its `->setAttribute(CLIENT_ADDRESS, $request->ip())` reads the request while `TrustProxies` has not yet run: `ip()` falls through to `REMOTE_ADDR`, and `getScheme()` reports `http` on an HTTPS request. The symptom is a `client.address` that equals `network.peer.address` for every span, while the application itself resolves the client correctly — rate limiters and audit logs keyed on `$request->ip()` are unaffected, which is what makes the telemetry look like the bug and the app look fine. Verify before assuming a proxy is misconfigured: if `client.address == network.peer.address` everywhere and `url.scheme` is `http` behind TLS, it is this ordering, not the gateway. Fix it by tagging after the middleware — a global middleware placed after `TrustProxies` that copies `$request->ip()` onto the current span — never by rewriting the gateway's headers.
