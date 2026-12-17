---
date: 2026-12-17
keywords: ["docker", "cache-key", "multi-stage", "dockerfile", "github-actions"]
aliases: ["first FROM is a builder stage", "composer-first Dockerfile cache key"]
trigger-on: ["dockerfile-multi-stage-cache-key"]
---

## Key a build cache on the target's `FROM` stage — the first `FROM` is often a builder

When a CI workflow derives a cache key by hashing a Dockerfile, hashing only the *first* `FROM` line keys the cache on the wrong image in a multi-stage build whose first stage is a dependency builder (a composer/vendor stage ahead of the runtime `php`/`node` stage): a runtime base-image bump leaves the key unchanged, and a builder bump busts the cache for nothing. Hash the preamble before the first `FROM` (ARGs live there, so a base-image ARG change must move the key) plus every stage up to and including the first stage whose image belongs to the runtime family you care about. Match the image repository name rather than splitting naively on `/` — the reference may carry a registry with a port (`registry.example:5000/team/php`). When no stage matches, fall back to hashing the whole file.
