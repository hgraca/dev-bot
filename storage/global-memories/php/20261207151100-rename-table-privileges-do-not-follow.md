---
date: 2026-12-07
keywords: ["php", "mariadb", "rename-table", "privileges", "information-schema"]
---

## MariaDB has no RENAME DATABASE, and privileges do not follow a rename

`RENAME TABLE old.t TO new.t` is metadata-only and atomic, but it needs **ALTER + DROP on the source** and **CREATE + INSERT on the destination**, and `CREATE DATABASE` needs a global CREATE — while the renamed tables keep the *source* schema's grants, so an app whose user is scoped `GRANT ALL ON \`core\`.*` gets `Access denied` on `transfers` immediately after a successful rename. Check the model before planning: `SELECT GRANTEE FROM information_schema.USER_PRIVILEGES` lists global holders, and an empty `information_schema.SCHEMA_PRIVILEGES` means every grant is `*.*` — which is what made staging's shared RMS workable. Triggers and views block a cross-schema rename outright (`ERROR 1435`, `ERROR 1450`), while routines are simply left behind: they are not renamed, so a `.`-qualified or unqualified `CALL` from the new schema fails. Prefer the slower copy (`mysqldump | mysql` into a new schema, keeping the source) when the data matters; a rename is only safe when nothing else can still be writing.
