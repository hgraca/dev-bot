---
date: 2026-11-23
keywords: ["docker", "buildkit", "secret mount", "exec.secretenv", "codebuild"]
aliases: ["COMPOSER_AUTH build secret", "build-arg token leak"]
trigger-on: ["dockerfile-build-secret", "composer-auth-docker-build"]
---

## `RUN --mount=type=secret,env=VAR` needs BuildKit 0.13+, and an old daemon fails it outright

To give a private-registry token (e.g. `COMPOSER_AUTH`) to one build step without baking it into the image, use a BuildKit secret: `docker build --secret id=composer_auth,env=COMPOSER_AUTH` plus `RUN --mount=type=secret,id=composer_auth,env=COMPOSER_AUTH composer install` behind `# syntax=docker/dockerfile:1`. Do not use `--build-arg` + `ARG`: an ARG consumed by a `RUN` is recorded in the image history (`docker history --no-trunc`), so the token ships to ECR (and a bare `--build-arg` without a matching `ARG` is silently ignored). The `env=` option on the mount is the newer `exec.secretenv` capability (dockerfile frontend 1.10 / BuildKit 0.13, Docker Engine 26+); the `syntax` line pulls the new frontend, but the daemon's BuildKit must support it, otherwise the build fails with `requested experimental feature exec.secretenv is not supported by build server, please update`. AWS CodeBuild `aws/codebuild/amazonlinux-x86_64-standard:4.0` ships Docker 20.10.24 and fails this way; `standard:5.0`/`6.0` ship Docker 29.9.2 + buildx 0.38.1 and work. Portable fallback that works on any BuildKit with secrets: mount the secret as a file and read it in the shell — `RUN --mount=type=secret,id=composer_auth COMPOSER_AUTH="$(cat /run/secrets/composer_auth)" composer install`. The CLI side `--secret id=…,env=…` is fine on old daemons. `docker buildx build --check` validates syntax but not the server capability. Verify the result with `docker history --no-trunc <img> | grep -c github-oauth` → 0.
