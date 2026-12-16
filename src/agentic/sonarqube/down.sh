#!/usr/bin/env bash
# src/agentic/sonarqube/down.sh
# Stop every rendered per-project SonarQube MCP gateway.
#
# The compose files live under storage/sonarqube/<slug>/, outside bin/up.sh's
# discovery and bin/down.sh's compose set; --remove-orphans collects them at
# machine teardown, and this stops each one on its own compose file so the
# rendered mounts and ports are what compose resolves.
# =============================================================================

set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEV_BOT_ROOT="${DEV_BOT_ROOT:-$(cd "${MODULE_DIR}/../../.." && pwd)}"
export DEV_BOT_ROOT

# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

main() {
  local root compose
  root="$(_sonarqube_runtime_root)"
  if ! command -v docker >/dev/null 2>&1; then
    _skip "sonarqube — docker not found, nothing to stop"
    return 0
  fi
  if [[ ! -d "${root}" ]]; then
    _skip "sonarqube — no rendered gateway, nothing to stop"
    return 0
  fi
  local found=0
  for compose in "${root}"/*/docker-compose.yml; do
    [[ -f "${compose}" ]] || continue
    found=1
    if (
      cd "$(dirname "${compose}")" &&
        SONARQUBE_TOKEN="${SONARQUBE_TOKEN:-}" \
          docker compose -f "${compose}" down
    ) >/dev/null 2>&1; then
      # Clear the gateway identity and allocation so a later session may
      # switch URL or project key and reclaim the port after `devbot down`.
      rm -f "$(dirname "${compose}")/url" "$(dirname "${compose}")/project_key" \
        "$(dirname "${compose}")/port" "$(dirname "${compose}")/project"
      _ok "sonarqube gateway stopped ($(basename "$(dirname "${compose}")"))"
    else
      _warn "sonarqube gateway could not be stopped ($(basename "$(dirname "${compose}")"))"
    fi
  done
  if [[ "${found}" -eq 0 ]]; then
    _skip "sonarqube — no rendered gateway, nothing to stop"
  fi
}

main "$@"
