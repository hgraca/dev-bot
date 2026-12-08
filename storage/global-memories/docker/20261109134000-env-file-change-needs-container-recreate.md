---
date: 2026-11-09
keywords: ["docker", "compose", "env_file", "config-cache", "app-url"]
---

## Editing a compose env_file does not reach a running container

`env_file` is read when the container is created. Editing `.env.production` and running `docker compose up -d` without `--force-recreate` leaves the running container with the old environment, and running `php artisan config:cache` inside it re-bakes the old value — so `config:show` still reports the previous setting after the file was changed. Force-recreate the services that read it (`up -d --force-recreate app queue-worker scheduler`), then run `config:cache` again. Seen with `APP_URL` on the production app: the file and the deploy were correct, but stored-media URLs kept the old host until the containers were recreated.
