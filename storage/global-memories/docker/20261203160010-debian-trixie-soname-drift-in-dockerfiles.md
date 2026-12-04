---
date: 2026-12-03
keywords: ["docker", "debian", "trixie", "soname", "libicu"]
aliases: ["bookworm to trixie", "libzip4 libicu72"]
---

## Moving a Dockerfile from bookworm to trixie breaks hardcoded sonames

A Dockerfile that purges its build dependencies and then reinstalls the runtime libraries **by bookworm package name** fails on trixie with `Unable to locate package`: trixie ships `libzip5` (not `libzip4`) and `libicu76` (not `libicu72`). The trap is silent when reading the Dockerfile — the package list looks ordinary — and only surfaces when the image is actually built, because apt resolves the names at build time. The failure mode is a hard build error, not a runtime one, so a repo whose CI does not build the image on pull requests will only discover it on deploy. Fix by naming the trixie sonames, and grep every changed Dockerfile for versioned runtime libraries (`libicu[0-9]+`, `libzip[0-9]+`) before rebuilding. In the GET-E estate this hit `positioning-flights-api/.docker/fpm-dev.Dockerfile`; the deployed images did not purge, so they were unaffected.
