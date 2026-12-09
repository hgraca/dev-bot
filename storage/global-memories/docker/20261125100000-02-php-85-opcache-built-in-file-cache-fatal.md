---
date: 2026-11-25
keywords: ["docker", "php 8.5", "opcache", "file_cache", "docker-php-ext-install"]
aliases: ["Failed loading Zend extension opcache.so", "opcache.file_cache must be a full path"]
trigger-on: ["php-85-upgrade", "php-opcache-ini"]
---

## On PHP 8.5 OPcache is built in: drop opcache.so, and file_cache must point to a real directory

PHP 8.5 compiles OPcache statically, so the official images have no `opcache.so`: `docker-php-ext-install opcache` fails, and an ini line `zend_extension=opcache.so` prints `Warning: Failed loading Zend extension 'opcache.so'` on every PHP start (CLI, FPM, every artisan/composer call). Remove both; the remaining `opcache.*` settings still apply. Also, 8.5 refuses to start (`Fatal Error opcache.file_cache must be a full path of an accessible directory`) when `opcache.file_cache` points at a missing directory, which 8.4 silently tolerated (the file cache simply never wrote). Either create the directory with the right permissions or drop the line; dropping it keeps the effective 8.4 behaviour.
