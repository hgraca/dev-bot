---
date: 2026-11-29
keywords: ["postgres", "pg_dumpall", "restore", "verify"]
aliases: ["scratch database", "dump verification", "federated_user"]
---

## A `pg_dumpall` cannot be verified in one scratch database

`pg_dumpall` emits one `\connect <db>` section per database, and the sections **collide** when they are loaded into a single scratch database: Keycloak and another app can both define the same table name (`federated_user` is the common example), so the verification fails with `relation "..." already exists` on a dump that is perfectly good. Deleting the `\connect` lines, which is the obvious fix, is what causes it.

Verify per database instead: read the `\connect` names out of the dump, create `<db>_restore_check` for each, split the dump by section on the host (`awk` tracking the current `\connect` target), and restore each section into its own scratch database before dropping it. Drop the cluster-level statements (`CREATE|DROP|ALTER DATABASE|ROLE`) first — they cannot run against a database-scoped connection, and `--clean` dumps are full of them. Also note a dump taken with `pg_dumpall` begins with `\restrict <token>` on PostgreSQL 17.6+, which psql handles but a naive parser does not.
