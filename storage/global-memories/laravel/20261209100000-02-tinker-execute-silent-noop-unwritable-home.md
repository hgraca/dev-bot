---
date: 2026-12-09
keywords: ["laravel", "tinker", "psysh", "docker exec", "HOME"]
aliases: ["tinker does nothing", "psysh config directory"]
---

## `php artisan tinker --execute` silently runs nothing when HOME is not writable

Running `docker exec --user <uid>:<gid> <app> php artisan tinker --execute '…'` as a host UID that has no home in the container leaves `HOME=/`; PsySH prints only `User Notice: Writing to directory /.config/psysh is not allowed.` and then executes none of the code — no output, exit 0, no error, so a "drop tables + delete migration row" snippet looks successful while nothing changed (a following `migrate` then reports "Nothing to migrate"). Pass a writable home: `docker exec -e HOME=/tmp …`. Always print a verification value at the end of the snippet so a silent no-op is visible.
