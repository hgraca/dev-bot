---
date: 2026-12-11
keywords: ["laravel", "s3", "filesystem", "prefix", "presigned-url"]
trigger-on: ["laravel-s3-disk-prefix", "s3-url-prefix"]
---

## A Laravel S3 disk's `prefix` is applied to storage and to generated URLs alike

It is tempting to conclude that Laravel's S3 driver reads only `root` and that a disk's `prefix` key is inert. It is not: `FilesystemManager::createFlysystem()` wraps the adapter in a path-prefixed adapter when `prefix` is non-empty, and `FilesystemAdapter::__construct()` builds its own URL prefixer from `root` and then re-prefixes with `prefix`, so writes, `url()` and `temporaryUrl()` all carry both segments and stay consistent. The practical consequence is double-segmenting: a disk that already declares `prefix => 'photos'` and gains an environment-scoped `root` ends up writing `root/photos/<key>`, not `root/<key>`. Read `FilesystemAdapter::__construct()` and `createFlysystem()` in the installed framework before reasoning about which key wins — and prefer moving a segment into `root` only after confirming both call sites produce the same path, since existing objects then keep their keys.
