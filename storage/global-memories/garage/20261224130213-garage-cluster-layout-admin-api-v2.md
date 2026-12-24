---
date: 2026-12-24
keywords: ["garage", "admin-api", "cluster-layout", "v2"]
aliases: ["garage layout assign API", "ApplyClusterLayout", "UpdateClusterLayout", "GetClusterStatus"]
trigger-on: ["garage-cluster-layout", "garage-admin-api"]
---

## Assigning a Garage node's cluster layout over the admin API v2 (queries are GET, mutations POST)

On Garage's v2 admin API, queries are `GET` with no body and mutations are `POST` with a JSON body, authenticated with `Authorization: Bearer <admin_token>`: `GET /v2/GetClusterStatus` returns `{nodes:[{id: <64-hex node id>, ...}]}` and `GET /v2/GetClusterLayout` returns `{version, roles:[{id, zone, capacity, tags}], stagedRoleChanges}`. To assign a single-node layout: `POST /v2/UpdateClusterLayout` with `{"roles":[{"id":"<64-hex node id>","zone":"dc1","capacity":1073741824,"tags":[]}]}` — this only **stages** the change (the response shows `stagedRoleChanges` while `roles` stay as they were) — then `POST /v2/ApplyClusterLayout` with `{"version": <current version + 1>}` to commit it, after which `GetClusterLayout` shows the role and the incremented version. `UpdateClusterLayout` with `{}` is a harmless no-op returning the current layout, and re-posting the same role before applying is idempotent, so a bootstrap loop can exit when `roles` already matches the wanted role and `stagedRoleChanges` is empty. A `garage` CLI remote admin call needs `--rpc-host <node-id>@<host>:<port>` and `--rpc-secret`; the admin HTTP API needs only the admin token and the service address.
