---
name: devbot:makefile
description: "Use when running project commands through make or setting up makefiles. Triggers on 'make test', 'make up', 'makefile'."
---

# Makefile

## When to Apply

- Running CLI commands inside the application container — `docker-exec` resolves which container
  from the compose project (`--list` shows the candidates) and execs there in one call.
- Starting or stopping the development environment.
- Creating the makefiles structure for a new project, or extending an existing one.

## Rules

- Read the repository's own `Makefile`/`Makefile.proj.mk` before assuming a target exists; target names and per-file runners differ per project.
- Never bypass the Makefile — extend it when the lifecycle changes.
- Run CLI commands inside the `app` container **when the project has one**.
- In a polyrepo project, run `make` from the **owning project's** directory, against
  that project's container (`devbot tool project-for-path <path>` finds it). The polyrepo's
  Makefile, if any, is not the project's.

## Detect the runner first

This skill describes the DevTools app-container model. Not every repository uses it; dev-bot itself
runs `make test` on the host, and some libraries have no container at all.

| Repository shape                                                  | How to run                                                                                                                                                                            |
| ----------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Has `Makefile.proj.mk` + `PROJECT_NAME` + a compose `app` service | `make <target>`; the `.docker-wrap-%` rule runs it in the app container                                                                                                               |
| Has a Makefile but no app container                               | Run the target on the host — do not force `docker compose`                                                                                                                            |
| Linked worktree                                                   | Check `PROJECT_NAME`: if it pins the main checkout's container, `make` reads the main tree. Run `docker exec` with an explicit `--workdir`/`cd`, or a worktree-scoped compose project |
| `make up`/compose `exec -it`                                      | Needs a TTY: do not redirect stdin from `/dev/null` (see `devbot:shell-strategy`)                                                                                                     |

When the Makefile has per-file targets (`make t FILE=...`, `make ut`, `make unit`), read the
`Makefile.proj.mk` target definition rather than guessing — aliases differ between repositories.

## Makefiles structure

The canonical makefiles live in `/home/herberto/Development/Get-e/dev-tools/src/Make/`. The same files are bundled as reference templates in this skill's `assets/` directory.

| File                     | Role                                                                     |
| ------------------------ | ------------------------------------------------------------------------ |
| `Makefile`               | Main entry point — centrally managed by DevTools, shared across projects |
| `Makefile.php.mk`        | PHP-specific targets (composer, artisan, phpunit, static analysis)       |
| `Makefile.java.mk`       | Java-specific targets                                                    |
| `Makefile.proj.mk`       | Project-specific targets — committed, `include`d by the main Makefile    |
| `Makefile.local.mk`      | Personal, git-ignored targets                                            |
| `Makefile.vars.local.mk` | Personal, git-ignored variable overrides                                 |

The main `Makefile` `include`s `Makefile.proj.mk`, `Makefile.local.mk`, and `Makefile.vars.local.mk` when present.

## Creating the structure for a new project

1. Copy `assets/Makefile` into the project root as `Makefile`.
2. Copy the language-specific `assets/Makefile.<lang>.mk` matching the project's stack (e.g. `Makefile.php.mk` for PHP, `Makefile.java.mk` for Java).
3. Add project-specific targets to `Makefile.proj.mk` (committed). Do **not** edit the main `Makefile` — it is centrally managed and overwritten on update.
4. Personal workflow targets go in `Makefile.local.mk`; variable overrides in `Makefile.vars.local.mk` (both git-ignored).

## Key conventions

- `.SILENT` and `MAKEFLAGS += --no-print-directory` mute make noise; `.DEFAULT_GOAL := help`.
- `help` scans `Makefile`, `Makefile.proj.mk`, and `Makefile.local.mk` for `##` comments to build the command list — every public target should carry a `## description`.
- `.docker-wrap-%` pattern rule runs the dotted target inside the `app` container when not already inside Docker — the mechanism behind `test`, `static`, `unit`, `ut`, `cov`, `fix`, `lint`, `cs`, `stan`, `arch`, etc.
- Namespace-prefix aggregate targets — `init`, `preinstall`, `install`, `db`, `migrate`, `seed`, `generate`, `workers` — run every `init-*`, `install-*`, `db-*`, … target found across all included files. `preinstall-*` is the one `up-worktree` runs after the app container is up and before `install`, for generated code the dependency install boots.
- Docker helpers: `RUN` (container not yet booted), `EXEC` (container booted), `EXEC_ROOT` (as root), `SH`.
- `UID`/`GID` map the host user into the container to avoid permission mismatches.

## Lifecycle commands

- `make help` — list all available commands
- `make up` / `make down` — start / stop the dev environment
- `make app` — open a shell in the running app container
- `make run CMD='...'` — run a command inside the app container
- `make init` / `make install` / `make update` — initialize / install / update dependencies
- `make test` / `make static` / `make unit` / `make ut` / `make cov` — run the test suite
- `make lint` / `make cs` / `make stan` / `make rect` / `make arch` — run static analysis / fixers

## Assets

Reference makefiles (templates) are bundled in this skill, copied verbatim from the canonical
`get-e/dev-tools` `src/Make/` at tag **`0.7.79.0`** — compare that tag against dev-tools' latest
before trusting a bundled copy, nothing keeps them in sync automatically:

- `assets/Makefile`
- `assets/Makefile.php.mk`
- `assets/Makefile.java.mk`

## See also

- `devbot:make-tests` skill
