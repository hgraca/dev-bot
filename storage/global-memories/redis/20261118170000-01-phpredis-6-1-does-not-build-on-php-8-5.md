---
date: 2026-11-18
keywords: ["redis", "phpredis", "php 8.5", "install-php-extensions"]
aliases: ["php_smart_string.h", "pecl redis build failure"]
trigger-on: ["dockerfile-php-extensions", "phpredis-install"]
---

## phpredis 6.1.0 does not compile on PHP 8.5 — pin 6.3.0

`install-php-extensions redis-6.1.0` (the pin used by `core` and `hotels-api`, both on PHP 8.4) fails on a `php:8.5.x` image with `common.h:14: fatal error: ext/standard/php_smart_string.h: No such file or directory`, because PHP 8.5 removed that header. phpredis 6.3.0 (PECL latest as of 2026-11) builds and loads (`phpversion('redis') === '6.3.0'`). When copying another repo's Redis setup onto a PHP 8.5 image, bump the pin in every Dockerfile and in the CI setup-php `extensions` list together; repos still on 8.4 with 6.1.0 will hit the same error when they move to 8.5. Also never pipe `docker compose build` through `tail` when checking it — the pipeline reports tail's exit 0 and the container silently starts on the old image.
