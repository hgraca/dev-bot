---
date: 2026-11-30
keywords: ["docker", "logs", "volume-ownership", "www-data", "json-file"]
trigger-on: ["docker-log-volume", "container-log-rotation"]
---

## A shared log volume splits between a root worker and a www-data pool

Mounting one named volume at the application's log directory for every process looks like durable logging and is a trap. A fresh volume is created `root:root 0755`, so a php-fpm pool running as `www-data` cannot write into it; and even after a chown, whichever process writes first for a given file owns it, so the other identity cannot append. Under `LOG_LEVEL=warning` the failure surfaces from inside the log handler, so the exception that was meant to be written turns a 500 into a blank fatal — the change breaks the thing it was added to observe. Logging to the stream instead (`LOG_STACK=stderr`) sidesteps ownership, directory creation and rotation entirely, and Docker's `json-file` driver bounds it with `max-size`/`max-file`; keep those in one top-level `x-logging` anchor merged into every service, or the next service added is silently uncapped. Also: an absent log directory proves nothing — Monolog creates it on first write, so it is missing only while nothing has logged at or above the configured level.
