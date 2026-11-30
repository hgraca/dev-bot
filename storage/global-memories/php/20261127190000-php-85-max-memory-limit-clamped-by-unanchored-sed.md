---
date: 2026-11-27
keywords: ["php", "max_memory_limit", "memory_limit", "ini_set", "php.ini"]
aliases: ["memory ceiling", "512M clamp", "Failed to set memory_limit"]
trigger-on: ["php-ini-memory-limit", "dockerfile-php-base-image", "php-8-5-upgrade"]
---

## An unanchored `s/memory_limit = .*/` in a PHP Dockerfile silently creates 8.5's memory ceiling

PHP 8.5 introduced `max_memory_limit`, an `INI_SYSTEM` ceiling on `memory_limit` (default `-1`, no ceiling). The official `php.ini-production` ships the two directives on consecutive lines — `430: memory_limit = 128M` then `431: max_memory_limit = -1` — so the extremely common Dockerfile idiom `sed -i "s/memory_limit = .*/memory_limit = ${phpmemlimit}/" php.ini` is unanchored and rewrites **both** lines: the ceiling silently becomes `${phpmemlimit}` (512M in most of this org's images). The symptom appears only at run time, from the application's own `ini_set('memory_limit', '2G')`: `Warning: Failed to set memory_limit to 2147483648 bytes. Setting to max_memory_limit instead (currently: 536870912 bytes)`, and frameworks that convert warnings to exceptions (Laravel) turn it into an abort — so the export/import path fails rather than runs slowly. On PHP ≤ 8.4 the directive does not exist and the unanchored match is inert, which is why the trap stays latent until a base-image bump. Diagnose by reading the two lines out of the built ini, not by grepping the repo — nothing in the repo names the ceiling. Fix by anchoring both seds (`s/^memory_limit = .*/`, `s/^max_memory_limit = .*/`), setting the ceiling explicitly from a build arg, and adding `grep -qx "max_memory_limit = <value>"` so the build fails if a future base moves the line. Precedence matters when debugging: `php.ini` is overridden by a scanned `conf.d/*.ini` and by a php-fpm `php_admin_value`, and appending a second `max_memory_limit` only works because PHP takes the last occurrence of a duplicated key.
