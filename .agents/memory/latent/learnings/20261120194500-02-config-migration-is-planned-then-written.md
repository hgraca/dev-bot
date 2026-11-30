---
date: 2026-11-20
keywords: ["migration", "devbot", "transaction", "config-rewrite"]
---

# A config migration that touches several files is planned, then written

`migrate_kubectl_clusters.py`'s downgrade rewrites the global catalogue **and**
every registered project's `kubectl` selection — two files and N projects that
must agree. Three attempts got the failure behaviour wrong, each caught in review:

1. **Never write the shared file first.** The catalogue was written before the
   selections; a project that failed to parse then left the catalogue in the
   array form while that project still listed the old key. Nothing could repair
   it: the key → AWS-name mapping only existed in the object form.
2. **Ordering is not atomicity.** Writing the projects first still leaves an
   earlier project rewritten when a later one fails — it now points at a name the
   array form does not have.
3. **Plan everything, then write.** Load and compute every rewrite into memory
   first (`_plan_selection` returns `(path, original, rewritten)`), write only
   once all of them validated, and roll back the applied ones if a write fails.
   Any failure before the write phase writes nothing, so the run is consistent
   and a retry starts from the same place.

A project config that cannot be read is a **failure**, not "nothing to rewrite":
silently skipping it is what made the downgrade report success with inconsistent
configs.

The same session also established the versioning rule: a migration whose release
was never cut is rewritten in place, not superseded by a new version — no user
can have run it, and two migrations for one change would run twice for anyone
crossing both.
