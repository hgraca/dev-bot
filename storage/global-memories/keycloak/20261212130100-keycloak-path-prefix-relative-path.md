---
date: 2026-12-12
keywords: ["keycloak", "KC_HTTP_RELATIVE_PATH", "KC_HOSTNAME", "reverse-proxy", "path-prefix"]
trigger-on: ["keycloak-path-prefix"]
---

## A path-prefixed Keycloak needs KC_HTTP_RELATIVE_PATH when the proxy keeps the prefix

`KC_HOSTNAME` with a path (for example `https://host/auth`) only changes the URLs Keycloak generates; it does not move the path the server listens on. If the reverse proxy forwards the context path unchanged, set `KC_HTTP_RELATIVE_PATH` to that same path (`/auth`) so the server expects it; if the proxy strips the prefix, keep the default `/` and rely on the full `KC_HOSTNAME` plus `KC_PROXY_HEADERS` (or the proxy's `X-Forwarded-Prefix`). A mismatch produces 404s or links and redirects pointing at the wrong location, and Keycloak logs a misconfiguration warning when the hostname path differs from the relative path.
