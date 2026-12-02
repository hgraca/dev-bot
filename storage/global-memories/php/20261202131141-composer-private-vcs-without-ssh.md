---
date: 2026-12-02
keywords: ["php", "composer", "git", "vcs", "github-token"]
aliases: ["composer install without ssh", "private vcs dependency in container"]
trigger-on: ["composer-private-vcs", "composer-no-ssh"]
---

## Installing private `git@github.com:` composer deps where SSH is absent

A project whose `composer.json` pins private dependencies as `git@github.com:GET-E/<repo>.git` cannot resolve them in a container that ships `git` but no `ssh` — the error is `Failed to clone … git was not found` or `cannot run ssh: No such file or directory`. Installing `openssh-client` does not help: there are no keys in the image either.

Two env vars make it work with an HTTPS token, no SSH anywhere:

```
COMPOSER_AUTH='{"github-oauth":{"github.com":"<token>"}}'
GIT_CONFIG_COUNT=1
GIT_CONFIG_KEY_0='url.https://github.com/.insteadOf'
GIT_CONFIG_VALUE_0='git@github.com:'
```

Pass them with `docker run -e COMPOSER_AUTH` (name only, not `-e VAR=value`) so the token never lands in `ps` or the shell history. The `insteadOf` rewrite turns every SSH remote into HTTPS, and `COMPOSER_AUTH` authenticates the clone.

Before blaming credentials, check the vendor tree: a `vendor/` hard-linked or copied from another checkout can be *incomplete* (a `cp -al` aborts on the first permission-denied file), which surfaces as `Failed opening required …/SomeClass.php` rather than an install error.
