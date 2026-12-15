---
date: 2026-12-11
keywords: ["docker", "docker-compose", "worktree", "project-name"]
trigger-on: ["compose-exec-wrong-checkout", "worktree-test-wrong-tree"]
---

## A compose file with a fixed `name:` makes `exec` from a worktree hit the main checkout's container

Docker Compose picks its project name in this order: `-p`/`--project-name`, then `COMPOSE_PROJECT_NAME`, then the top-level `name:` in the file, then the directory name. A compose file that hardcodes `name:` therefore gives every worktree of the same repository the _same_ project, so `docker compose exec app …` from a linked worktree attaches to the container that is already running for the main checkout — which mounts the main checkout at the working directory. The command then executes against the wrong tree, and a test suite run from a worktree silently grades the main checkout's code; the only symptom is that your changes appear absent. Confirm with `docker compose … exec app sh -c 'ls /app/…'` or by checking whether a file you just edited is visible inside. Fix by overriding the name per worktree: `COMPOSE_PROJECT_NAME=<worktree-slug>-<repo> make test` (the environment variable wins over the file's `name:`), starting that project's stack once so the container exists. Watch two side effects: a bind-mount source that does not exist in a fresh worktree is created as an empty **directory** by Docker, after which the mount fails with `not a directory` until you remove it and copy the real file in; and any file the compose file mounts must exist before the first `up`.
