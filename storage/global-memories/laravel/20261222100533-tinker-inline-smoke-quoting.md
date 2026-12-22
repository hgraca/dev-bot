---
date: 2026-12-22
keywords: ["laravel", "tinker", "artisan", "php", "smoke-test"]
---

## Pass inline PHP to `artisan tinker --execute` through an env var, not `$(cat file)`

`php artisan tinker --execute="$(cat snippet.php)"` lets the shell expand `$variable` before PHP sees
it and fails silently; passing a file path as the tinker argument (`php artisan tinker snippet.php`)
only echoes the code and drops to the prompt. A snippet piped into interactive `php artisan tinker`
executes correctly, and for non-interactive use put one-line code in an environment variable
(`docker exec -e SMOKE="$CODE" … sh -c 'php artisan tinker --execute="$SMOKE"'`).
