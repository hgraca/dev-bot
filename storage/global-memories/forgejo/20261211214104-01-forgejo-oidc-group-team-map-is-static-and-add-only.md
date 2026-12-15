---
date: 2026-12-11
keywords: ["forgejo", "oidc", "group-team-map", "admin-group", "organisations"]
aliases: ["forgejo per-org admin", "group to team mapping", "instance admin flag"]
trigger-on: ["forgejo-oidc-group-mapping", "forgejo-oauth2-admin-group"]
---

## A Forgejo OAuth2 source maps groups to org teams statically, at sign-in, add-only

`forgejo admin auth add-oauth|update-oauth` takes `--group-claim-name`, `--admin-group` and `--group-team-map` (JSON `{"<group>": {"<org>": ["<team>"]}}`, plus `--group-team-map-removal`), and `--dyn-group-maps` for placeholder/pattern variants of the same. `--admin-group` is a **single** exact group name — that group, and only it, becomes the instance administrator, recomputed at every sign-in; team membership from the map is granted on each sign-in and, without the `-removal` flag, never taken away, so grants made by hand in the UI survive. The map needs the claim to carry bare group names (an `oidc-group-membership-mapper` with `full.path=false`) and the org/team to exist, or the entry is a no-op for that login. To keep one organisation from ever reaching another's rights, enumerate the entries from the source of truth (one per group, each aimed at the org named by its own prefix) rather than writing a pattern: a pattern is the thing that later hands a new group someone else's team. Pass the whole source's flags again on `update-oauth` — it rewrites the row from what it is given, so an omitted flag is blanked.
