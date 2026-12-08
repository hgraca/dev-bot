---
date: 2026-12-07
keywords: ["docker", "compose", "bind-mount", "volume"]
aliases: ["not a directory", "missing mount source", "compose creates the source"]
trigger-on: ["compose-bind-mount-missing-source", "docker-bind-mount"]
---

## Compose creates a missing bind-mount source as a **directory**, then refuses it

A `- ./file.ini:/etc/x/file.ini` mount whose host path does not exist does not
fail with "missing file". Docker creates the source as an empty directory, and
the next start dies with a message about the *destination*:

    error mounting "…/xdebug.overrides.ini" … not a directory

which sends you looking at the container image rather than the host.

It bites a fresh checkout in particular: anything gitignored that compose mounts
by path (php overrides, xdebug ini, `.env`) is absent, so the first `up`
silently converts the missing file into a directory — and a later `cp src dst`
then copies *into* that directory instead of replacing it. Check the source with
`file`, remove the directory, and copy the tracked `.dist` file in before the
next `up`.
