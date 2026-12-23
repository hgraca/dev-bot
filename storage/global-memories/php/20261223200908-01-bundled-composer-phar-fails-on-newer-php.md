---
date: 2026-12-23
keywords: ["php", "composer", "phar", "phpunit"]
---

## An old bundled composer.phar fails on a newer PHP — run a current composer in a container

A composer.phar committed years ago can fatal on a newer PHP before doing any work:
`TypeError: stream_context_create(): Argument #1 ($options) must be an array with valid
callbacks as values, cannot access protected method Composer\Util\RemoteFilesystem::callbackGet()`
in `StreamContextFactory`. Regenerate the lock with a current composer in a container instead —
`docker run --rm --user "$(id -u):$(id -g)" -e HOME=/tmp -e COMPOSER_HOME=/tmp/composer -v "$PWD":/app
-w /app composer:2.11 update --no-interaction` — and run phpunit/phpstan through the same image's
php (`--entrypoint php`) when the host PHP lacks `dom`/`mbstring`/`xmlwriter`, since the composer
image carries them.
