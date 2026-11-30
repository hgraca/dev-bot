---
date: 2026-11-28
keywords: ["keycloak", "service-account", "admin-api", "401"]
aliases: ["client_credentials admin access", "realm-management roles not working"]
---

## A Keycloak 26 service account can be refused by the admin API with every role granted

On Keycloak 26.8.2 a confidential client with `serviceAccountsEnabled`, granted `manage-users`, `view-users` and `query-groups` from `realm-management` (and later the whole `realm-admin` composite), obtained a valid access token and was still answered **401** by `/admin/realms/<realm>/users`. Eliminated in turn: missing roles (the token's `resource_access` listed them), missing audience (adding an `oidc-audience-mapper` for `realm-management` gave `aud: realm-management`, still 401), fine-grained admin permissions (`adminPermissionsEnabled` was `false` on the realm), a disabled service account or client (both `enabled: true`), and a broken provider (the master-realm admin token answered 200 on the same endpoint). A realm user holding the same role could not be tested because the realm's `admin-cli` refused the password grant with `invalid_grant`. Note that `ADMIN_FINE_GRAINED_AUTHZ_V2` and `ADMIN_V2` are enabled by default in this image — treat a 401 on a service-account admin call as unresolved rather than as a role problem, and consider doing the privileged work from a component that already holds a credential that provably works.
