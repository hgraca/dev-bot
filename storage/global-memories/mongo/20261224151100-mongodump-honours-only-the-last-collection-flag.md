---
date: 2026-12-24
keywords: ["mongo", "mongodump", "mongorestore", "nsInclude"]
---

## mongodump honours only the last repeated --collection

Passing `--collection` more than once to `mongodump` does not dump each collection: only the last
value is used and the archive silently contains that one collection alone (the "writing
`db.collection`" lines show which). Run one `mongodump` per collection in a loop, or pass repeated
`--nsInclude="db.collection"` filters instead. `mongorestore --nsFrom="db.*" --nsTo="target.*"` then
moves the archive's namespaces into another database.
