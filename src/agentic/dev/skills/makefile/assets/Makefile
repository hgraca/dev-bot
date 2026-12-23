########################################################################################################################
#
# ATTENTION
# Do not change this file, it is managed by the DevTools repo.
# If you need to change it, you must change it there, otherwise it will be overwritten on the next update.
# Targets specific to your project, add them to .make/Makefile.proj.mk
# If you need targets specific to your personal workflow, add them to .make/Makefile.local.mk
# If you need to override variables specific to your personal workflow, add them to .make/Makefile.vars.local.mk
#
# How this works:
# `make` will show all make targets, except hidden targets (the ones starting with a dot, it `.test`
# Some targets, like `init` will run all targets starting with `init-`
#
########################################################################################################################

# Mute all `make` specific output. Comment this out to get some debug information.
.SILENT:
.DEFAULT_GOAL := help
MAKEFLAGS += --no-print-directory
SHELL=/bin/bash
EXEC_SHELL=/bin/bash
# if there is a file or folder with the name of the target, add to the phony list:
.PHONY: app down-worktree up-worktree
# SECONDEXPANSION is needed to be able to resolve `psr4: .docker-wrap-$$@` to `psr4: .docker-wrap-psr4`
.SECONDEXPANSION:

ARCH := $(shell uname -m)
OS := $(shell uname -s 2>/dev/null)
ROOT_PATH := $(CURDIR)
UID ?= "$(shell id -u)"
GID ?= "$(shell id -g)"

IS_TTY := $(shell [ -t 0 ] && echo 1)
ifeq ($(IS_TTY),1)
    TTY_FLAG := -t
else
    TTY_FLAG :=
endif

_IS_WORKTREE := $(shell [ "$$(git rev-parse --git-dir 2>/dev/null)" != "$$(git rev-parse --git-common-dir 2>/dev/null)" ] && echo 1 || echo 0)
# Compose accepts only lowercase letters, digits, '-' and '_' in a project name, and it must
# start with a letter or digit. scripts/slug-name.sh also disambiguates the names that the
# transformation would otherwise collapse ("feature.v1" vs "feature-v1").
_DIR_NAME := $(shell if [ -x ./scripts/slug-name.sh ]; then ./scripts/slug-name.sh "$$(basename "$(CURDIR)")" "$(CURDIR)"; else basename "$(CURDIR)" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9_-]/-/g; s/^[^a-z0-9]/w&/'; fi)
# The main checkout's directory name. In a linked worktree the common dir still points at
# the main checkout's .git, so this names the project the same from either checkout.
# The same identity feeds a hostname label in a worktree, and DNS labels cannot contain
# underscores, so the host-facing prefixes use a dashed form.
_HOST_DIR_NAME := $(shell if [ -x ./scripts/slug-name.sh ]; then ./scripts/slug-name.sh --host "$(_DIR_NAME)" "$(CURDIR)"; else n="$$(basename "$(CURDIR)")"; m=$$(printf '%s' "$$n" | tr '[:upper:]' '[:lower:]' | tr '_' '-'); s=$$(printf '%s' "$$m" | sed 's/[^a-z0-9-]/-/g; s/^[^a-z0-9]/w&/'); if [ "$$s" = "$$n" ] && [ $${#s} -le 50 ]; then printf '%s' "$$s"; else d=$$(printf '%s' "$$n" | (sha256sum 2>/dev/null || shasum -a 256) | cut -c1-8); printf '%s-%s' "$$(printf '%s' "$$s" | cut -c1-40)" "$$d"; fi; fi)
_MAIN_DIR_NAME := $(shell d=$$(git rev-parse --git-common-dir 2>/dev/null); [ -n "$$d" ] && { dir="$$(basename "$$(cd "$$d/.." && pwd)")"; if [ -x ./scripts/slug-name.sh ]; then ./scripts/slug-name.sh "$$dir" "$$(cd "$$d/.." && pwd)"; else printf '%s' "$$dir" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9_-]/-/g; s/^[^a-z0-9]/w&/'; fi; })
ifeq ($(_MAIN_DIR_NAME),)
  _MAIN_DIR_NAME := $(_DIR_NAME)
endif
# Absolute path to the main checkout; empty outside a git repository.
_MAIN_CHECKOUT := $(shell d=$$(git rev-parse --git-common-dir 2>/dev/null); [ -n "$$d" ] && (cd "$$d/.." && pwd))
# Project identity defaults to the main checkout's directory; Makefile.proj.mk (and the
# *.local.mk overrides) may pin it.
PROJECT_NAME ?= $(_MAIN_DIR_NAME)

ifneq ("$(wildcard Makefile.proj.mk)","")
  include Makefile.proj.mk
endif

ifneq ("$(wildcard Makefile.local.mk)","")
  include Makefile.local.mk
endif

ifneq ("$(wildcard Makefile.vars.local.mk)","")
  include Makefile.vars.local.mk
endif

# The vendored dev-tools checkout. Pin it in Makefile.proj.mk when your Composer
# vendor namespace differs, e.g. `DEV_TOOLS_DIR ?= vendor/acme/dev-tools`.
DEV_TOOLS_DIR ?= vendor/dev-tools

# Domain suffix of the local hosts this project publishes. Pin it in
# Makefile.proj.mk when your stack has its own, e.g. `HOSTS_DOMAIN ?= acme.local`.
HOSTS_DOMAIN ?= localhost

# The shared docker network the dev-tools compose stack creates. Pin it in
# Makefile.proj.mk to match the name that stack declares.
SHARED_NETWORK ?= shared-dev

# The project's stable host base. Declare it in Makefile.proj.mk (PROJECT_BASE ?= <base>)
# when the project's name differs from its main checkout directory. Otherwise it comes from
# PROJECT_NAME, which for an unpinned project is already the main checkout's directory — so
# a worktree host is "<worktree-dir>.<main-dir>.$(HOSTS_DOMAIN)", never "<dir>.<dir>".
ifndef PROJECT_BASE
  PROJECT_BASE := $(PROJECT_NAME)
endif
# PROJECT_BASE becomes "<base>.$(HOSTS_DOMAIN)", so it is normalised here and every consumer
# (compose and the init-hosts recipes alike) sees the same dashed value.
_PROJECT_BASE_RAW := $(PROJECT_BASE)
override PROJECT_BASE := $(subst _,-,$(_PROJECT_BASE_RAW))

# A worktree overrides the project identity with its own directory name, so parallel
# worktrees get distinct compose projects, containers and Traefik hosts. Running after
# the includes already beats a Makefile.proj.mk value; `override` additionally defeats a
# PROJECT_NAME/TRAEFIK_SUBDOMAIN supplied on the command line or in the environment.
ifeq ($(_IS_WORKTREE),1)
  # The project name is the compose project, the container prefix and the Traefik router name, so it
  # has to be unique on the machine, not just inside this repository. A bare worktree directory name
  # is not: the same branch checked out as a worktree of two projects collides, and `docker exec
  # <dir>-app-1` then reaches whichever container started first. Qualifying it with the main
  # checkout's directory keeps them apart. The host is unaffected - it comes from
  # _HOST_DIR_NAME and PROJECT_BASE below.
  override PROJECT_NAME := $(_DIR_NAME)-$(_MAIN_DIR_NAME)
  override TRAEFIK_SUBDOMAIN := $(_HOST_DIR_NAME)
endif

ENV_VARS=env UID=${UID} GID=${GID} DEV_APP_IMG=${DEV_APP_IMG} JAVA_OPTS=${JAVA_OPTS} PROJECT_NAME=${PROJECT_NAME}
# Opt-in long-running companions of `up`, declared in the project's .env: a project
# that needs its workers or its frontend dev server running as part of the dev stack
# sets AUTO_START_<NAME>=true there, and `down` tears the matching profiles down. `up`
# reads them from .env when it reaches that step, because `make init` creates the file.
ifdef TRAEFIK_SUBDOMAIN
  ENV_VARS += TRAEFIK_SUBDOMAIN=${TRAEFIK_SUBDOMAIN}
  TRAEFIK_SUBDOMAIN_PREFIX := ${TRAEFIK_SUBDOMAIN}.
endif
# The project's own subdomain with a trailing dot (empty when TRAEFIK_SUBDOMAIN is unset).
# A worktree's value is the dashed directory name, so it is always a valid hostname label.
# It is NOT worktree-scoped, so a project that SETS TRAEFIK_SUBDOMAIN gets this prefix in
# the main checkout too; a worktree needs a separate prefix for its host.
ENV_VARS += TRAEFIK_SUBDOMAIN_PREFIX=${TRAEFIK_SUBDOMAIN_PREFIX}
# PROJECT_BASE is used to build "<base>.$(HOSTS_DOMAIN)", and DNS labels cannot contain
# underscores, so the exported value is the dashed form.
_HOST_PROJECT_BASE := $(PROJECT_BASE)
ENV_VARS += PROJECT_BASE=${_HOST_PROJECT_BASE}

# Empty in the main checkout, "<worktree-dir>." inside a worktree, with underscores dashed
# because the value becomes a hostname label. Prefix the literal
# main host with it in a Traefik rule — Host(`${WORKTREE_PREFIX}api.hotels.$(HOSTS_DOMAIN)`) —
# so a worktree is scoped to "<dir>.<main-host>" while the main checkout is unchanged.
# Use it instead of TRAEFIK_SUBDOMAIN_PREFIX when the project has its own subdomain or
# more than one host.
ifeq ($(_IS_WORKTREE),1)
  WORKTREE_PREFIX := $(_HOST_DIR_NAME).
else
  WORKTREE_PREFIX :=
endif
ENV_VARS += WORKTREE_PREFIX=${WORKTREE_PREFIX}

# use when the container is not booted yet
RUN=$(ENV_VARS) docker compose -f .docker/compose.dev.yml run --rm app
# A linked worktree has a .git *file*, so the hooks directory must come from git itself.
HOOKS_DIR := $(shell git rev-parse --git-path hooks 2>/dev/null || echo .git/hooks)
# use when the container is already booted
# Forward APP_ENV into the container
# (e.g. the phpunit DB targets).
EXEC_ENV=$(if $(strip $(APP_ENV)),-e APP_ENV=$(APP_ENV),)
EXEC=docker exec -i $(TTY_FLAG) $(EXEC_ENV) --workdir /app --user ${UID}:${GID} ${PROJECT_NAME}-app-1
EXEC_ROOT=docker exec -i $(TTY_FLAG) $(EXEC_ENV) --workdir /app --user 0:0 ${PROJECT_NAME}-app-1
SH=$(EXEC) /bin/bash

IS_DOCKER := $(shell ./scripts/is-in-docker.sh)
.docker-wrap-%:
ifeq ($(IS_DOCKER),1)
	$(MAKE) ".$*" $(MAKEOVERRIDES)
else
	$(EXEC) $(MAKE) ".$*" $(MAKEOVERRIDES)
endif

.docker-wrap-root-%:
ifeq ($(IS_DOCKER),1)
	$(MAKE) ".$*" $(MAKEOVERRIDES)
else
	$(EXEC_ROOT) $(MAKE) ".$*" $(MAKEOVERRIDES)
endif

# .DEFAULT: If the command does not exist in this makefile
# default: If no command was specified
.DEFAULT default:
	if [ -f ./Makefile.custom.mk ]; then \
	    $(MAKE) -f Makefile.custom.mk "$@"; \
	else \
	    if [ "$@" != "default" ]; then echo "Command '$@' not found."; fi; \
	    $(MAKE) help; \
	    if [ "$@" != "default" ]; then exit 2; fi; \
	fi

help:  ## Show this help
	@echo
	@echo "Usage:"
	@echo "     [ENV=VALUE] [...] make [command] [ARG=VALUE]"
	@echo "     make my-target"
	@echo "     NAMESPACE=\"dummy-app-namespace\" RELEASE_NAME=\"another-dummy-app\" make my-target"
	@echo
	@echo
	@echo "Available commands:"
	@echo
	@for file in Makefile Makefile.proj.mk Makefile.local.mk; do \
		if [ -f $$file ]; then \
			echo "$$file"; \
			echo ""; \
			grep -E '^[^#[:space:]].*:' $$file | \
			grep -vE '^default|^\.|^_|=' | \
			awk -F: '{\
				target=$$1; \
				match($$0, /##[[:space:]]*(.*)/); \
				desc = RSTART ? substr($$0, RSTART+3, RLENGTH-3) : ""; \
				printf "  \033[36m%-50s\033[0m %s\n", target, desc \
			}'; \
			echo; \
		fi \
	done

up-worktree: ## Boot a linked worktree, starting shared services from the main checkout
ifeq ($(_IS_WORKTREE),0)
	@echo -e "\033[31mERROR: 'make up-worktree' must run from a linked git worktree.\033[0m"; \
	echo -e "\033[31mUse 'make up' in the main checkout instead.\033[0m"; \
	exit 1
else
	$(MAKE) init-vendor-dev-tools
	echo -e "\n\n====== Ensuring host has all requirements... ====== \n"
	ROOT_PATH=${ROOT_PATH} ./scripts/host-requirements/run.sh
	$(MAKE) init
	@if [ -z "$(_MAIN_CHECKOUT)" ]; then \
		echo -e "\033[31mERROR: could not resolve the main checkout from this worktree.\033[0m"; \
		exit 1; \
	fi
	echo -e "\n\n====== Starting shared services from the main checkout... ====== \n"
	$(MAKE) -C "$(_MAIN_CHECKOUT)" -f "$(CURDIR)/Makefile" init-vendor-dev-tools
	$(MAKE) -C "$(_MAIN_CHECKOUT)" -f "$(CURDIR)/Makefile" shared-up
	echo -e "\n\n====== Bringing up worktree app container to install dependencies... ====== \n"
	$(ENV_VARS) docker compose -f .docker/compose.dev.yml up -d app
	$(MAKE) preinstall
	$(MAKE) install
	echo -e "\n\n====== Bringing up worktree containers... ====== \n"
	$(ENV_VARS) docker compose -f .docker/compose.dev.yml up -d
	$(MAKE) migrate
	$(MAKE) seed
	$(MAKE) generate
	if [ "$$(sed -n 's/^AUTO_START_FRONTEND=//p' .env 2>/dev/null | tail -1 | tr -d "\"' ")" = "true" ]; then \
		echo -e "\n\n====== Starting the frontend... ====== \n"; \
		$(MAKE) frontend; \
	fi
	if [ "$$(sed -n 's/^AUTO_START_WORKERS=//p' .env 2>/dev/null | tail -1 | tr -d "\"' ")" = "true" ]; then \
		WORKERS_LOG="$${TMPDIR:-/tmp}/$(PROJECT_NAME)-workers.log"; \
		echo -e "\n\n====== Starting the workers in the background (log: $${WORKERS_LOG})... ====== \n"; \
		$(MAKE) workers > "$${WORKERS_LOG}" 2>&1 & \
	fi
	echo -e "\n\nNOTE: If your browser doesn't trust the certificate, ignore it, or install '$(DEV_TOOLS_DIR)/src/Docker/traefik/ca/rootCA.pem'.\n\n"
endif

down-worktree: ## Shut down a linked worktree and remove its host from the hosts file
ifeq ($(_IS_WORKTREE),0)
	@echo -e "\033[31mERROR: 'make down-worktree' must run from a linked git worktree.\033[0m"; \
	echo -e "\033[31mUse 'make down' in the main checkout instead.\033[0m"; \
	exit 1
else
	$(MAKE) down
	# A host is only registered by the overlays that declare one (js, php), so a project
	# without `hosts-remove` still has to get through teardown — and must not be told a
	# host was removed when none was.
	@if $(MAKE) -n hosts-remove >/dev/null 2>&1; then \
		$(MAKE) hosts-remove; \
		echo -e "\n\n====== Worktree host removed ====== \n"; \
	else \
		echo -e "\n\n====== No project host is declared — nothing to remove ====== \n"; \
	fi
	echo -e "The directory can now be removed with: git worktree remove $(CURDIR)\n"
endif

shared-up: ## Start the shared dev services (run from the main checkout)
ifeq ($(_IS_WORKTREE),1)
	@echo -e "\033[31mERROR: run 'make shared-up' from the main checkout.\033[0m"; \
	exit 1
else
	$(ENV_VARS) docker compose -f $(DEV_TOOLS_DIR)/src/Docker/compose.shared.yml up -d
	echo -e "\n\n====== Waiting for Redis cluster to be ready... ====== \n"
	./scripts/wait-for-redis.sh
endif

up: ## Start the development environment, installs/updates all tools and dependencies
	# Explicitly first: `init` runs its prerequisites in alphabetical order, and init-local-ca
	# needs the vendored checkout this target provides.
	$(MAKE) init-vendor-dev-tools
	echo -e "\n\n====== Ensuring host has all requirements... ====== \n"
	ROOT_PATH=${ROOT_PATH} ./scripts/host-requirements/run.sh
	$(MAKE) init
	echo -e "\n\n====== Bringing up project app container to install dependencies... ====== \n"
	$(ENV_VARS) docker compose -f .docker/compose.dev.yml up -d app # so we can install the dependencies, including the shared composer file
	$(MAKE) preinstall
	$(MAKE) install
	echo -e "\n\n====== Bringing up shared containers... ====== \n"
	@if [ "$(_IS_WORKTREE)" = "1" ] && ! docker ps --filter "label=com.docker.compose.project=shared" --quiet | grep -q .; then \
		echo -e "\033[31mERROR: Shared containers are not running and this is a git worktree.\033[0m"; \
		echo -e "\033[31mUse 'make up-worktree' to start them from the main checkout.\033[0m"; \
		exit 1; \
	fi
	@if [ "$(_IS_WORKTREE)" = "1" ]; then \
		$(MAKE) -C "$(_MAIN_CHECKOUT)" -f "$(CURDIR)/Makefile" shared-up; \
	else \
		$(MAKE) shared-up; \
	fi
	echo -e "\n\n====== Waiting for Redis cluster to be ready... ====== \n"
	./scripts/wait-for-redis.sh
	echo -e "\n\n====== Bringing up project containers... ====== \n"
	$(ENV_VARS) docker compose -f .docker/compose.dev.yml up -d # needs to be after shared containers because it depends on them
	$(MAKE) migrate
	$(MAKE) seed
	$(MAKE) generate
	# Read from .env here rather than at parse time: `make init` creates it, so a first run would
	# otherwise see no flags and skip both.
	if [ "$$(sed -n 's/^AUTO_START_FRONTEND=//p' .env 2>/dev/null | tail -1 | tr -d "\"' ")" = "true" ]; then \
		echo -e "\n\n====== Starting the frontend... ====== \n"; \
		$(MAKE) frontend; \
	fi
	if [ "$$(sed -n 's/^AUTO_START_WORKERS=//p' .env 2>/dev/null | tail -1 | tr -d "\"' ")" = "true" ]; then \
		WORKERS_LOG="$${TMPDIR:-/tmp}/$(PROJECT_NAME)-workers.log"; \
		echo -e "\n\n====== Starting the workers in the background (log: $${WORKERS_LOG})... ====== \n"; \
		$(MAKE) workers > "$${WORKERS_LOG}" 2>&1 & \
	fi
	echo -e "\n\nNOTE: If your browser doesn't trust the certificate, ignore it, or install '$(DEV_TOOLS_DIR)/src/Docker/traefik/ca/rootCA.pem'.\n\n"

down: ## Shut down the development environment
	$(ENV_VARS) docker compose --profile workers --profile frontend -f .docker/compose.dev.yml down

down-all: ## Shut down the development environment including shared
ifeq ($(_IS_WORKTREE),1)
	@echo -e "\033[31mERROR: Cannot bring down shared containers from a worktree.\033[0m"
	@echo -e "\033[31mOther projects depend on them. Run 'make down-all' from the main repository.\033[0m"
	@exit 1
else
	$(MAKE) down
	$(ENV_VARS) docker compose -f $(DEV_TOOLS_DIR)/src/Docker/compose.shared.yml down
endif

purge: ## Remove all containers and volumes of development environment
	$(ENV_VARS) docker compose -f .docker/compose.dev.yml down --volumes --remove-orphans

purge-all: ## Remove all containers and volumes of development environment including shared
ifeq ($(_IS_WORKTREE),1)
	@echo -e "\033[31mERROR: Cannot purge shared containers from a worktree.\033[0m"
	@echo -e "\033[31mThis would destroy shared volumes (databases) that all projects depend on.\033[0m"
	@echo -e "\033[31mRun 'make purge-all' from the main repository if you really need to.\033[0m"
	@exit 1
else
	@echo -e "\033[33mWARNING: This will destroy ALL shared containers AND their volumes (MariaDB, MongoDB, OpenSearch data).\033[0m"
	@echo -e "\033[33mAll projects sharing these services will be affected.\033[0m"
	@read -p "Are you sure? [y/N] " confirm && [ "$$confirm" = "y" ] || (echo "Aborted."; exit 1)
	$(MAKE) purge
	$(ENV_VARS) docker compose -f $(DEV_TOOLS_DIR)/src/Docker/compose.shared.yml down --remove-orphans
	docker volume rm shared_mysql_data shared_mongo_data shared_opensearch_data 2>/dev/null || true
endif

restart: down up ## Restart running containers

app: ## Login to the running application container
	$(EXEC) /bin/bash

root: ## Login to the running application container as root
	$(EXEC_ROOT) /bin/bash

CMD ?= /bin/bash
run:
	$(EXEC) /bin/bash -c "$(CMD)"

PREFIX := init-
init: $(shell for f in $(MAKEFILE_LIST); do grep -o ^$(PREFIX)[^:]* $$f; done | sort -u) ## Run the project init scripts

PREFIX := preinstall-
preinstall: $(shell for f in $(MAKEFILE_LIST); do grep -o ^$(PREFIX)[^:]* $$f; done | sort -u) ## Run what the boot needs before dependencies install

PREFIX := install-
install: $(shell for f in $(MAKEFILE_LIST); do grep -o ^$(PREFIX)[^:]* $$f; done | sort -u) ## Install the application dependencies

PREFIX := db-
db: $(shell for f in $(MAKEFILE_LIST); do grep -o ^$(PREFIX)[^:]* $$f; done | sort -u) ## Reset the DB

PREFIX := migrate-
migrate: $(shell for f in $(MAKEFILE_LIST); do grep -o ^$(PREFIX)[^:]* $$f; done | sort -u) ## Run the application migrations

PREFIX := seed-
seed: $(shell for f in $(MAKEFILE_LIST); do grep -o ^$(PREFIX)[^:]* $$f; done | sort -u) ## Run the application seeders

PREFIX := generate-
generate: $(shell for f in $(MAKEFILE_LIST); do grep -o ^$(PREFIX)[^:]* $$f; done | sort -u) ## Run code generators

PREFIX := workers-
workers: $(shell for f in $(MAKEFILE_LIST); do grep -o ^$(PREFIX)[^:]* $$f; done | sort -u) ## Run the worker(s) for handling async messages

test: .$$@ ## Run all tests as in the CI
static: .$$@ ## Run all static analysis as in the CI
unit: .$$@ ## Run all unit tests as in the CI
ut: .$$@ ## Run all unit tests as in the CI, without bootstrapping the DB
ut-debug: .$$@ ## Run all unit tests as in the CI, in debug mode, without bootstrapping the DB
cov: .$$@ ## Run all unit tests as in the CI, outputting the code coverage
fix: .$$@ ## Run all code fixers

rect: .$$@ ## Correct the code ut to the last version
lint: .$$@ ## Lint the code
cs: .$$@ ## Fix coding standards
stan: .$$@ ## Run static analysis
stan-baseline: .$$@ ## Create the static analysis checker baseline
arch: .$$@ ## Test the architecture rules
arch-baseline: .$$@ ## Create the architecture rules checker baseline
crons: .$$@ ## Test that the CRON schedules are correctly configured

init-vendor-dev-tools:
	echo -e "\n\n====== Ensuring the dev-tools checkout is present ====== \n"
	# `up` reads compose.shared.yml from the vendored checkout, and vendor/ is ignored, so a fresh
	# clone has nothing to compose with. Projects that get dev-tools from Composer already have it.
	# The installer owns the pin parsing (a missing `version`, `latest`, inline comments) and exits
	# immediately when the checkout already matches, so it is the only thing that decides. A
	# Composer-managed vendor has no VERSION file and is left alone: replacing it would delete what
	# the package manager installed.
	@if [ -f "$(DEV_TOOLS_DIR)/VERSION" ] || [ ! -d "$(DEV_TOOLS_DIR)" ]; then \
		./scripts/install-dev-tools.sh; \
	else \
		echo "Present and package-managed, continuing..."; \
	fi

init-env:
	echo -e "\n\n====== Initialize local files ====== \n"
	if [ ! -f .env ] && [ -f .env.dist ]; then cp .env.dist .env || echo ".env already exists, skipping copy."; fi
	if [ ! -f Makefile.local.mk ]; then echo "# You can place your own make targets in this file" > Makefile.local.mk; fi
	if [ ! -f Makefile.vars.local.mk ]; then echo "# You can place your own makefile variables overrides in this file" > Makefile.vars.local.mk; fi
	echo -e "Done! \n"

init-docker-network:
	echo -e "\n\n====== Ensure the $(SHARED_NETWORK) docker network is created ====== \n"
	docker network inspect $(SHARED_NETWORK) >/dev/null 2>&1 || docker network create $(SHARED_NETWORK)
	echo -e "Done! \n"

init-docker-volumes:
	echo -e "\n\n====== Ensure the shared docker volumes are created ====== \n"
	docker volume inspect shared_mysql_data >/dev/null 2>&1 || docker volume create shared_mysql_data
	docker volume inspect shared_mongo_data >/dev/null 2>&1 || docker volume create shared_mongo_data
	docker volume inspect shared_opensearch_data >/dev/null 2>&1 || docker volume create shared_opensearch_data
	echo -e "Done! \n"

init-shared-hosts: ## Set up shared services in hosts file
	echo -e "\n\n====== Ensure the shared hosts are in the hosts file ====== \n"
ifeq ($(filter $(OS),Linux Darwin),$(OS)) # Linux|Mac
	@./scripts/ensure-hosts.sh traefik.$(HOSTS_DOMAIN) mailpit.$(HOSTS_DOMAIN) gotenberg.$(HOSTS_DOMAIN) opensearch.$(HOSTS_DOMAIN)
else # windows
	@powershell -Command \
		"if (-not (Select-String -Path '$$env:SystemRoot\System32\drivers\etc\hosts' -Pattern '127.0.0.1    traefik.$(HOSTS_DOMAIN)' -Quiet)) { \
			Add-Content -Path '$$env:SystemRoot\System32\drivers\etc\hosts' -Value '127.0.0.1    traefik.$(HOSTS_DOMAIN)' \
		}"
	@powershell -Command \
		"if (-not (Select-String -Path '$$env:SystemRoot\System32\drivers\etc\hosts' -Pattern '127.0.0.1    mailpit.$(HOSTS_DOMAIN)' -Quiet)) { \
			Add-Content -Path '$$env:SystemRoot\System32\drivers\etc\hosts' -Value '127.0.0.1    mailpit.$(HOSTS_DOMAIN)' \
		}"
	@powershell -Command \
		"if (-not (Select-String -Path '$$env:SystemRoot\System32\drivers\etc\hosts' -Pattern '127.0.0.1    gotenberg.$(HOSTS_DOMAIN)' -Quiet)) { \
			Add-Content -Path '$$env:SystemRoot\System32\drivers\etc\hosts' -Value '127.0.0.1    gotenberg.$(HOSTS_DOMAIN)' \
		}"
	@powershell -Command \
		"if (-not (Select-String -Path '$$env:SystemRoot\System32\drivers\etc\hosts' -Pattern '127.0.0.1    opensearch.$(HOSTS_DOMAIN)' -Quiet)) { \
			Add-Content -Path '$$env:SystemRoot\System32\drivers\etc\hosts' -Value '127.0.0.1    opensearch.$(HOSTS_DOMAIN)' \
		}"
endif
	echo -e "Done! \n"

docker-login: ## Login to AWS ECR so we can download the docker images
	echo -e "\n\n====== Logging in to AWS ECR ====== \n"
	aws configure sso
	aws ecr get-login-password --region eu-central-1 \
        | docker login --username AWS --password-stdin 599001845632.dkr.ecr.eu-central-1.amazonaws.com
dlogin: docker-login ## Alias for .docker-login, for backwards compatibility

lefthook-install: ## Install Lefthook
	echo -e "\n\n====== Installing Lefthook ====== \n"
	$(EXEC_ROOT) bash ./scripts/install-lefthook.sh

lefthook-download: ## Download the Lefthook binary into bin/ (used by the container installer)
	ROOT_PATH=${ROOT_PATH} ./scripts/install-lefthook.sh --download-only

project-name: ## Print the resolved Compose project name (used by the git hooks)
	@echo $(PROJECT_NAME)

# ARG1/ARG2 arrive as environment variables, not make variables: make would expand
# "$(...)" inside their values, so they never pass through make's expansion.
hook-run: ## Run a lefthook hook in the app container (used by the git hooks)
	$(ENV_VARS) docker compose -f .docker/compose.dev.yml exec -T app sh -c 'lefthook run $(HOOK) "$$@"' sh $${ARG1:+"$$ARG1"} $${ARG2:+"$$ARG2"}

hooks-install: ## Install Git hooks (uses lefthook from Docker)
	$(MAKE) lefthook-install
	echo -e "\n\n====== Installing Git hooks with Lefthook (Docker mode) ====== \n"
	mkdir -p "$(HOOKS_DIR)"
	printf '%s\n' '#!/bin/sh' 'set -e' 'root="$$(git rev-parse --show-toplevel)"' 'exec make -s --no-print-directory -C "$$root" hook-run HOOK=pre-commit' > "$(HOOKS_DIR)/pre-commit"
	printf '%s\n' '#!/bin/sh' 'set -e' 'root="$$(git rev-parse --show-toplevel)"' 'ARG1="$$1" ARG2="$$2" exec make -s --no-print-directory -C "$$root" hook-run HOOK=pre-push' > "$(HOOKS_DIR)/pre-push"
	chmod +x "$(HOOKS_DIR)/pre-commit" "$(HOOKS_DIR)/pre-push"
	echo "✔️  Git hooks installed successfully"

hooks-uninstall: ## Uninstall Git hooks
	echo -e "\n\n====== Uninstalling Git hooks ====== \n"
	rm -f "$(HOOKS_DIR)/pre-commit" "$(HOOKS_DIR)/pre-push"
	echo "✔️  Git hooks uninstalled successfully"

init-local-ca: install-local-ca ## Install the local CA in the host OS (runs automatically on make up)

install-local-ca: ## Install the local CA in the host OS (guarded for vendor availability)
	@if [ -f "./$(DEV_TOOLS_DIR)/src/Docker/traefik/ca/rootCA.pem" ]; then \
		echo -e "\n\n====== Installing local CA certificate ======\n"; \
		ROOT_PATH=${ROOT_PATH} ./scripts/host-requirements/local-ca/install.sh; \
	else \
		echo -e "\n\n====== Skipping local CA certificate (vendor/dev-tools not yet available) ======\n"; \
		echo "Run 'make install-local-ca' after 'make up' completes if you need the CA certificate."; \
	fi

BASE64_ENCODE_INPUT ?=.env.secrets
BASE64_ENCODE_OUTPUT ?=$(BASE64_ENCODE_INPUT).encoded
encode:
	@echo "📦 Encoding file: $(BASE64_ENCODE_INPUT)"
	@./scripts/functions/base64_encode.sh $(BASE64_ENCODE_INPUT) > $(BASE64_ENCODE_OUTPUT)
	@echo "✅ Encoded values written to $(BASE64_ENCODE_OUTPUT)"

BASE64_DECODE_INPUT ?=.env.secrets.encoded
BASE64_DECODE_OUTPUT ?=$(BASE64_DECODE_INPUT).decoded
decode:
	@echo "🔓 Decoding file: $(BASE64_DECODE_INPUT)"
	@./scripts/functions/base64_decode.sh $(BASE64_DECODE_INPUT) > $(BASE64_DECODE_OUTPUT)
	@echo "✅ Encoded values written to $(BASE64_DECODE_OUTPUT)"

DIR     ?= ../dev-tools.ai
CONTEXT ?= php.monolith
AGENT   ?= opencode
BRANCH  ?=
ai: ## Set up AI agent tooling by linking to the dev-tools repo (AGENT=opencode|claude BRANCH=optional-branch)
	echo -e "\n\n====== Setting up AI agent tooling ($(AGENT)) ====== \n"
	./scripts/setup-ai.sh "$(REPO)" "$(DIR)" "$(CONTEXT)" "$(AGENT)" "$(BRANCH)"
	echo -e "\nDone! \n"

ai-rm: ## Remove the symlinks created by the ai target (AGENT=opencode|claude)
	echo -e "\n\n====== Removing AI agent tooling symlinks ($(AGENT)) ====== \n"
	$(eval _AGENT_DIR  := $(if $(filter claude,$(AGENT)),.claude,.opencode))
	$(eval _AGENTS_FILE := $(if $(filter claude,$(AGENT)),CLAUDE.md,AGENTS.md))
	@for link in .ai/context $(_AGENT_DIR) $(_AGENTS_FILE) opencode.jsonc; do \
		if [ -L "$$link" ]; then \
			rm "$$link"; \
			echo "  removed $$link"; \
		else \
			echo "  $$link is not a symlink, skipping"; \
		fi \
	done
	@if [ -d .ai ] && [ -z "$$(ls -A .ai 2>/dev/null)" ]; then \
		rmdir .ai; \
		echo "  removed .ai (empty)"; \
	fi
	echo -e "\nDone! \n"

### <<<
