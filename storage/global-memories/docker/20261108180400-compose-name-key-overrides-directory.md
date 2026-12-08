---
date: 2026-11-08
keywords: ["docker", "docker-compose", "worktree", "project-name", "makefile"]
aliases: ["COMPOSE_PROJECT_NAME collision", "compose project name", "shared stack in a worktree"]
trigger-on: ["docker-compose-project-name", "git-worktree-compose", "compose-dev-service"]
---

## A compose file's `name:` key overrides the directory-derived project name

Docker Compose derives the project name from the working directory, unless the compose file declares `name: ${PROJECT_NAME:-app}`. That default makes every checkout in every git worktree start the _same_ stack: same container names, same volumes, same published ports — so a worktree's containers are silently the main checkout's, and a migration run there hits the shared database. The Makefile usually exports `PROJECT_NAME` (often as `basename $(CURDIR)`), which is why `make up` behaves and a hand-rolled `docker compose -f ... up -d` does not. Set `PROJECT_NAME=<dir>` explicitly on any direct compose call in a worktree, or change the file to `name: ${PROJECT_NAME:-}` and rely on the directory default.
