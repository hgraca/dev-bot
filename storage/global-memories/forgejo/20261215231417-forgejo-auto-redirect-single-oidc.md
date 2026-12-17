---
date: 2026-12-15
keywords: ["forgejo", "oidc", "oauth2", "login", "redirect"]
aliases: ["automatic sso", "login redirect", "single oauth provider", "landing page login"]
trigger-on: ["forgejo-oidc-auto-login"]
---

## Redirect a single OAuth2 source through the proxy and the login landing page

Forgejo 17 has no setting that sends `/user/login` to its only OAuth2 source when internal sign-in is disabled, so a signed-in browser visiting the forge still lands on the public home page with a Sign in link. Set `LANDING_PAGE = login` under `[server]` and have the reverse proxy redirect `^https://<host>/user/login/?(\?.*)?$` to `https://<host>/user/oauth2/<source>$1` with `permanent: false`. Keep the query capture and `$1` so `redirect_to` survives the hop, and make `<source>` exactly the registered OAuth2 source name (it is part of the IdP callback path `/user/oauth2/<source>/callback`). With the proxy interception, an active IdP session returns immediately and signs the browser in; without one the visitor reaches the IdP login form. The trade-off is that `/user/login` never reaches Forgejo, so its own flash page for a failed token exchange is bypassed and a persistent failure returns to the IdP.
