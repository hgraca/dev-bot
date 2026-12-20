---
date: 2026-12-19
keywords: ["keycloak", "idp-auto-link", "first-broker-login", "kcadm", "federated-identity"]
---

## Keycloak broker auto-link, provider quirks, and kcadm federated-identity reads

Verified against Keycloak 26.8.2:

- The default `first broker login` flow has no auto-link (Review Profile → Create User If Unique /
  Handle Existing Account → Confirm link → email or re-auth). To link existing accounts silently,
  create a custom basic flow with `idp-detect-existing-broker-user` (REQUIRED) then `idp-auto-link`
  (REQUIRED) and set it as the identity provider's `firstBrokerLoginFlowAlias`. A newly added
  execution is `DISABLED` until you PUT `requirement: "REQUIRED"` on it.
- `idp-auto-link` blocks the link when the broker email is not verified and `trustEmail` is off
  (CVE-2026-97175). Stock social providers (GitHub, Bitbucket, Microsoft, Facebook, GitLab) never
  mark the email verified in `BrokeredIdentityContext`, so `trustEmail: true` is required for them
  to auto-link at all; OIDC providers that send `email_verified` do not need it.
- Stock provider selection differs from the obvious API field: GitHub uses the `/user` `email`
  when present, else the primary from `/user/emails` (ignoring `verified`); Bitbucket uses the first
  item of `/user/emails` and its `account_id` as the subject (not `uuid`).
- A generic OIDC identity provider must not be configured with `validateSignature: "true"` /
  `useJwksUrl: "true"` unless `jwksUrl` is set; with neither it still works through `userInfoUrl`.
- `kcadm get users/<id>/federated-identity/<provider>` returns `Resource not found` on 26.8.2 even
  when the link exists. Read the list (`get users/<id>/federated-identity`) with
  `--fields identityProvider,userId --format csv --noquotes` and compare a fixed whole line.
- To detect a duplicate email without loading every user: `get users -q email=<address> -q
exact=true --fields id --format csv --noquotes` returns empty when no user holds it.
