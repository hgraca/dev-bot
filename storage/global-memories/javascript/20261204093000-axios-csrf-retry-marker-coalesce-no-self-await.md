---
date: 2026-12-04
keywords: ["javascript", "axios", "csrf", "interceptor", "retry"]
aliases: ["419 retry loop", "sanctum csrf-cookie loop", "interceptor awaits its own promise"]
trigger-on: ["axios-csrf-retry", "axios-interceptor-retry"]
---

## A CSRF retry interceptor needs a marker, a coalesced seed, and no self-await

Three traps, each of which turns a recovery path into the outage: (1) **Identify the seed request by a flag you set on its config, not by its URL.** axios normalises `error.config.url` (baseURL joined, leading slash dropped), so `request.url !== '/sanctum/csrf-cookie'` misses the seed, the seed's own 419 re-enters the retry branch, and it calls the seed function — which returns the very promise it is inside of, hanging every dependent request forever. Mark the request (`{ csrfSeed: true }`) and check the flag, keeping a URL/path check only as a second line of defence for callers that request the endpoint directly. (2) **Coalesce concurrent seeds.** A per-request `csrfRetried` guard alone still lets N parallel 419s issue N token fetches, which is the amplification a rate limiter then answers with 429 — share one in-flight promise, cleared in `finally`. (3) **Route every seed through that helper**, including login flows that fetch the cookie directly, or the unmarked ones race the coalesced one.
