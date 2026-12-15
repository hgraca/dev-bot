---
date: 2026-12-11
keywords: ["keycloak", "admin-api", "pagination", "groups", "members"]
aliases: ["max=200 truncation", "keycloak list endpoint pages"]
trigger-on: ["keycloak-admin-api-pagination", "keycloak-groups-list"]
---

## Keycloak's admin list endpoints answer one page, and a `max` cap truncates silently

`/admin/realms/<realm>/groups`, `/groups/{id}/members`, `/users` and similar collection endpoints take `first` and `max` and return only that page — the default is around 100, and passing `max=200` is a cap, not a promise of completeness. A caller that sends one request and treats the response as the whole collection loses everything past the page and, worse, succeeds: a map or a provisioned list built from it is quietly missing entries, with no error anywhere. Read until a page comes back shorter than `max`, merging the pages into one array (and bound the loop so a server that ignores `first` cannot spin forever); treat an unreadable page as a hard failure rather than shipping the partial list. Every consumer must paginate the same way — a lookup that stays capped will disagree with one that does not.
