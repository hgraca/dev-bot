---
date: 2026-12-22
keywords: ["sqlite", "wal", "shm", "cleanup"]
---

## Removing a SQLite database file leaves its -wal and -shm sidecars behind

A SQLite database running in WAL mode keeps two files beside it — `<db>-wal` and `<db>-shm` — and deleting the main file does not remove them. A cleanup or migration that removes a generated index by its primary name leaves the sidecars, so the containing directory never empties (an empty-directory check silently never fires) and the remnants resurface as untracked state. Delete the whole set — the database and both sidecars — and remove the directory only when that leaves it empty; a sweep that must spare unrelated files in the same directory removes exactly these three names.
