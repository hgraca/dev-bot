#!/usr/bin/env bash
# src/agentic/datasources/up.sh
# Project phase for a boot that already has the stack up — which is every herdr
# pane start: the launcher boot ran the machine phase, so this converges only
# what that phase cannot have covered since. It hands off to up-shared.sh's
# project mode, so the module keeps ONE implementation of the catalogue, the
# render and the sidecar convergence.
#
# Why the module needs this file at all: bin/up.sh dispatches the project phase
# by filename (`up.sh`), and the gateway is machine-level (`up-shared.sh`). The
# two scopes are split by which script the runner finds, not by a flag the
# runner cannot pass.
#
# Non-fatal by design: a pane start must never fail on a datasource step.
set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

exec bash "${MODULE_DIR}/up-shared.sh" --project-only "$@"
