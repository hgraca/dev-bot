---
date: 2026-11-28
keywords: ["keycloak", "x-frame-options", "iframe", "callback-uri", "logout"]
aliases: ["frame-ancestors", "post_logout_redirect_uri query string", "logout confirmation page"]
---

## Keycloak cannot be framed, and rejects a query string on the post-logout URI

Keycloak 26 sends `X-Frame-Options: SAMEORIGIN` and `Content-Security-Policy: frame-src 'self'; frame-ancestors 'self'; object-src 'none'` on both `protocol/openid-connect/auth` and `protocol/openid-connect/logout` — verified against a running 26.8.2 realm. So an application on another host cannot put the login or logout page in an iframe: the frame renders blank. The headers are per-realm page protection, not per-endpoint, so relaxing them for one endpoint also lets any site frame the *login form* (credential clickjacking). The workable pattern for a silent sign-out is a popup: `window.open('/logout', name, …)`, the server redirects it to the provider with `id_token_hint`, and the opener closes the window once it lands back on its own origin. Second trap on the same path: `post_logout_redirect_uri` must match a registered URI exactly, so a marker such as `…/?signed-out=1` is refused with "Invalid redirect uri" — pass a query-free URI and detect the return by the popup's own location instead. A confirmation page appears only when no `id_token_hint` is available (the relying party lost its in-memory token, or another tab already signed out).
