---
date: 2026-11-18
keywords: ["laravel", "tinker", "psysh", "artisan"]
aliases: ["php artisan tinker < file", "tinker parse error", "name is already in use"]
trigger-on: ["artisan-tinker-script"]
---

## A script piped into `php artisan tinker` must be bare statements — no `<?php`, no `use`

`php artisan tinker < script.php` does run and exit (a heredoc piped inline can still hang — see
the 20260911120001 note), but PsySH evaluates the file line by line as REPL input, so two things
fail that work in a real PHP file: a leading `<?php` is a parse error (`unexpected '<'`), and
`use App\Models\Foo;` dies with _"Cannot use … because the name is already in use"_ because PsySH
pre-imports the app's classes. Write the file as bare statements and reference classes
fully-qualified (`\App\Models\Order::query()`). Useful shape for one-off app work: wrap writes in
the tenant scope (`useTenant(...)`), echo a JSON result at the end, and pipe the file through
`docker compose cp` + `exec -T app sh -c 'php artisan tinker < /tmp/x.php'`.
