---
date: 2026-11-03
keywords: ["laravel", "storage-fake", "testing"]
aliases: ["Storage::fake", "storage_path in tests"]
---

## Storage::fake does not reach code that reads storage_path() directly

`Storage::fake('local')` swaps the disk root for a temp directory, so `Storage::disk('local')->put(...)` and `assertExists` all work. It does **not** move `storage_path('app/private')`, so any class that walks the filesystem with `File::allFiles(storage_path(...))` still sees the real, empty directory — while the test's fake file sits somewhere else entirely.

The symptom is a test that asserts a file is _in_ an archive and fails with the archive simply not containing it, with no error anywhere: the fake wrote, the code looked elsewhere.

Two ways out: inject the root so the test can point it at the fake, or accept the real path and clean up after yourself (`Storage::disk('local')->put(...)`, then delete in the test, or the existing `File::deleteDirectory(storage_path('app/private/...'))` teardown). Prefer the first when the class is new; the second is fine for a one-off assertion and keeps the production code free of a seam that exists only for a test.
