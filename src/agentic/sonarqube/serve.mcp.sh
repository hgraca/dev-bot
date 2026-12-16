#!/usr/bin/env bash
# src/agentic/sonarqube/serve.mcp.sh
# Ensure this project's shared SonarQube MCP HTTP gateway is running, then
# bridge the harness's stdio JSON-RPC to it.
#
# Symlinked into the project harness dirs by init.sh:
#   .opencode/sonarqube-serve.mcp.sh
#   .claude/sonarqube-serve.mcp.sh
#
# One gateway container per project, named dev-bot-sonarqube-mcp-<slug>, started
# on first connect and reused by every session of that project. The harness
# entry stays stdio, so enabling the MCP at runtime starts the launcher.
#
# stdout belongs to the MCP protocol: every launcher message goes to stderr.
#
# The token is never written to a config file: compose interpolates it from this
# process's environment into the container, and the bridge sends it as the
# per-request Authorization header.
# GATE: This module must work on Ubuntu, Fedora, and macOS.
# =============================================================================

set -euo pipefail

# Resolve the real module dir through the symlink (versions.env lives there).
SOURCE="${BASH_SOURCE[0]}"
while [[ -L "${SOURCE}" ]]; do
  DIR="$(cd -P "$(dirname "${SOURCE}")" && pwd)"
  SOURCE="$(readlink "${SOURCE}")"
  [[ "${SOURCE}" != /* ]] && SOURCE="${DIR}/${SOURCE}"
done
MODULE_DIR="$(cd -P "$(dirname "${SOURCE}")" && pwd)"

# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

if [[ -z "${SONARQUBE_TOKEN:-}" ]]; then
  echo "FATAL: SONARQUBE_TOKEN is unset — the SonarQube MCP server cannot authenticate." >&2
  exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "FATAL: docker is required to run the SonarQube MCP server. Run 'devbot install' (module sonarqube)." >&2
  exit 1
fi

if ! command -v bun >/dev/null 2>&1; then
  echo "FATAL: bun is required to run the SonarQube MCP bridge." >&2
  exit 1
fi

PROJECT_DIR="$(_sonarqube_project_root "$(pwd)")"

# The global lock only guards port allocation and the rendered compose: a slow
# image pull must not hold up another project's gateway.
if ! _sonarqube_lock; then
  echo "FATAL: could not lock the SonarQube gateway state." >&2
  exit 1
fi
trap _sonarqube_unlock EXIT

SLUG="$(_sonarqube_slug "${PROJECT_DIR}")"

if ! PORT="$(_sonarqube_port "${PROJECT_DIR}" "${SLUG}")"; then
  echo "FATAL: no free SonarQube gateway port is available." >&2
  exit 1
fi

if ! _sonarqube_check_config "${SLUG}"; then
  exit 1
fi

_sonarqube_unlock
trap - EXIT

if ! _sonarqube_compose_lock "${SLUG}"; then
  echo "FATAL: could not lock the SonarQube gateway start." >&2
  exit 1
fi
trap _sonarqube_unlock EXIT

# Rendered under the project lock so the changed/unchanged decision reflects
# whatever a concurrent session's start finished writing.
if ! _sonarqube_write_compose "${PROJECT_DIR}" "${SLUG}" "${PORT}"; then
  echo "FATAL: could not render the SonarQube gateway compose." >&2
  exit 1
fi
COMPOSE_FILE="${_SONARQUBE_COMPOSE_FILE}"
COMPOSE_CHANGED="${_SONARQUBE_COMPOSE_CHANGED}"
TOKEN_OVERRIDE="${_SONARQUBE_TOKEN_OVERRIDE}"

CONTAINER_NAME="dev-bot-sonarqube-mcp-${SLUG}"
RUNNING="$(docker inspect -f '{{.State.Running}}' "${CONTAINER_NAME}" 2>/dev/null || true)"

# A token change alone must not recreate the shared gateway: when the base
# definition is unchanged, reuse the container (start it if stopped) so the
# bridge's per-request Authorization carries the session's own token.
if [[ -n "${RUNNING}" && "${COMPOSE_CHANGED}" == "0" ]]; then
  if [[ "${RUNNING}" != "true" ]] && ! docker start "${CONTAINER_NAME}" >&2; then
    echo "FATAL: the SonarQube gateway container failed to start." >&2
    exit 1
  fi
elif ! (
  cd "$(dirname "${COMPOSE_FILE}")" &&
    docker compose -f "${COMPOSE_FILE}" -f "${TOKEN_OVERRIDE}" up -d --no-deps
) >&2; then
  echo "FATAL: the SonarQube gateway container failed to start." >&2
  exit 1
fi

_sonarqube_unlock
trap - EXIT

# /health is the gateway's unauthenticated liveness endpoint; an exited
# container fails fast instead of waiting out the timeout. Wall-clock bounded so
# the launcher stays inside the manifest's 120 s MCP timeout.
_probe_healthy() {
  local url="$1"
  if command -v curl >/dev/null 2>&1; then
    curl -sf -o /dev/null --max-time 2 "${url}"
  else
    python3 -c 'import sys, urllib.request; urllib.request.urlopen(sys.argv[1], timeout=2)' \
      "${url}" >/dev/null 2>&1
  fi
}

_wait_healthy() {
  local port="$1" container="$2" timeout="${SONARQUBE_READY_TIMEOUT:-90}" started=${SECONDS}
  local url="http://127.0.0.1:${port}/health" running
  while (( SECONDS - started < timeout )); do
    if _probe_healthy "${url}"; then
      return 0
    fi
    running="$(docker inspect -f '{{.State.Running}}' "${container}" 2>/dev/null || true)"
    if [[ "${running}" == "false" ]]; then
      echo "FATAL: the SonarQube gateway container '${container}' has exited." >&2
      return 1
    fi
    sleep 1
  done
  echo "FATAL: sonarqube gateway did not become healthy at http://127.0.0.1:${port}/ after ${timeout}s" >&2
  return 1
}

if ! _wait_healthy "${PORT}" "${CONTAINER_NAME}"; then
  exit 1
fi

exec bun run "${MODULE_DIR}/bridge.ts" "http://127.0.0.1:${PORT}/mcp"
