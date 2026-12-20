---
date: 2026-12-18
keywords: ["forgejo", "token", "scope", "read:user"]
aliases: ["forgejo /api/v1/user 403", "token owner lookup"]
trigger-on: ["forgejo-token-owner-resolution"]
---

## Resolving a Forgejo token's owner needs the `read:user` scope

`GET /api/v1/user` returns `403 {"message":"token does not have at least one of required scope(s): [read:user]"}` for a token minted with only repository/org scopes, even though that token works for repo endpoints. Adding `read:user` to every minted token lets each cached token resolve its own owner; bump the stored token-scheme marker when adding a scope so previously cached tokens are re-minted instead of reused. Fail closed when any lookup fails rather than publishing a partial owner list — a stale cached token can belong to a different administrator than the one the current run would mint as, and purging that owner revokes the credential.
