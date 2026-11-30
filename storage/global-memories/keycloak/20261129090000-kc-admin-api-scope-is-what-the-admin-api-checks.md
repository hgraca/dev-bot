---
date: 2026-11-29
keywords: ["keycloak", "kc-admin-api", "service-account", "admin-rest-api", "401"]
aliases: ["admin api audience check", "service account 401 keycloak 26.8"]
---

## Keycloak 26.8's admin API wants its own scope, not just the role

From 26.8 the Admin REST API verifies that a bearer token was issued *for it*: the token must carry the built-in **`kc-admin-api`** client scope, which contributes both `scope: kc-admin-api` and an `aud` entry for the realm's admin URL (`https://<host>/admin/realms/<realm>`). Keycloak creates that scope in every realm and assigns it to `admin-cli` and `security-admin-console` only — a custom client with a service account and the right realm role (`manage-users`, `view-users`, …) still gets `401 {"error":"HTTP 401 Unauthorized"}` with no log line explaining it. Adding an "Audience" mapper by hand is **not** enough: the scope must be attached (default or optional, and if optional it must be requested with `scope=kc-admin-api`). Attach it with `PUT /admin/realms/<realm>/clients/<id>/default-client-scopes/<scope-id>`; a client role also needs the `roles` scope, or `resource_access` stays empty. Two consequences for anything that caches an admin token: a token issued before the scope was attached keeps failing until it expires, so drop the cached token and retry once on `401`; and `admin-cli`'s own tokens keep working, which makes the failure look like a permissions problem on the custom client when it is not.
