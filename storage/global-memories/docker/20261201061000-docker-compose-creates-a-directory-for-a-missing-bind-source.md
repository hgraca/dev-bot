---
date: 2026-12-01
keywords: ["docker", "compose", "bind-mount", "volume-mount"]
aliases: ["not a directory docker mount", "docker creates a directory for a missing bind source"]
---

## Docker compose turns a missing bind-mount source into a directory

When a service mounts a host **file** that does not exist yet — `- ./php.overrides.ini:/usr/local/etc/php/conf.d/overrides.ini` — `docker compose up` silently creates the host path as a *directory* and then fails with `error mounting …: not a directory: Are you trying to mount a directory onto a file (or vice-versa)?`. Creating the real file afterwards changes nothing: the container that compose already created keeps the directory inode, so every later `up` reports the same error even though `ls` shows a regular file. The fix is to empty and remove the auto-created directory (`rm <dir>/<file>` inside it, then `rmdir <dir>`), write the real file, and **recreate** the project's containers — `PROJECT_NAME=… docker compose … down` then `up`; `up --force-recreate` alone leaves the stale mount on Docker Desktop. Always check `file <path>` when a docker mount complains: a directory where a config file belongs is the signature of this, and it is created before any error is printed.
