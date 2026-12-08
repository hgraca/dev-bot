---
date: 2026-11-08
keywords: ["laravel", "activitylog", "soft-deletes", "foreign-key", "spatie"]
aliases: ["deleteQuietly", "deleting a model logs its own deletion"]
trigger-on: ["spatie-activitylog", "teardown-migration", "tenant-delete"]
---

## Deleting a model that logs activity writes a row after the subject is gone

With spatie/laravel-activitylog, `$model->delete()` fires `deleted`, which writes an `activity_log` row whose `subject_id` points at the row that has just been removed — so on a table with a foreign key back to that subject (a tenant id, a parent id) the insert fails with `SQLSTATE[23000]`. The symptom appears only in teardown code, where a cascade of deletes ends with the parent. Use `$model->deleteQuietly()` when destroying a parent whose own log entries cannot outlive it, and delete its child rows first in dependency order: the tenant foreign keys are `NO ACTION`, so every child that points at the parent must be gone before the parent's `DELETE`.
