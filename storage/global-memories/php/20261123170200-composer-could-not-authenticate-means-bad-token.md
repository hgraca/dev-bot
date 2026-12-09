---
date: 2026-11-23
keywords: ["php", "composer", "COMPOSER_AUTH", "github-oauth"]
aliases: ["Could not authenticate against github.com", "composer 401 vs 404"]
---

## Composer "Could not authenticate against github.com" on every package means the token is bad, not missing

Two different composer failures point at two different causes. A missing GitHub token fails only the private packages, with `…/zipball/<sha> file could not be downloaded (HTTP/2 404)`, because GitHub hides private repos from anonymous requests while public packages still download. A token that is present but invalid (expired, revoked, a leftover placeholder like `<tvoj token>`, or malformed JSON in `COMPOSER_AUTH`) makes GitHub answer 401 for every dist download, so composer prints `Failed to download <pkg> from dist: Could not authenticate against github.com` for public packages too (symfony/*, laravel/framework) and ends in `AuthHelper.php`. Check the token with `curl -s -o /dev/null -w '%{http_code}' -H "Authorization: token $T" https://api.github.com/user` (expect 200); for a local test the quickest valid value is `export COMPOSER_AUTH="{\"github-oauth\":{\"github.com\":\"$(gh auth token)\"}}"`.
