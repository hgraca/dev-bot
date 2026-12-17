#!/usr/bin/env bash
# =============================================================================
# src/agentic/md-search/update.sh
# Updates the md-search CLI to the latest npm version.
#
# GATE: This module must work on Ubuntu, Fedora, and macOS.
# =============================================================================

set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

main() {
  _info "md-search — update"

  if ! command -v bun >/dev/null 2>&1; then
    _error "bun not found — cannot update md-search. Install Bun first: https://bun.sh"
    return 1
  fi

  local before=""
  if command -v md-search >/dev/null 2>&1; then
    before="$(md-search --version 2>/dev/null || echo 'unknown')"
  fi

  # Self-healing: an install that adopts md-search via update+reinit has no
  # binary yet, so installing the latest is the same call either way.
  if [[ -n "${before}" ]]; then
    _info "Updating md-search via bun (global)..."
  else
    _warn "md-search not installed — installing instead of updating"
  fi

  if bun add -g md-search >/dev/null 2>&1; then
    local after
    after="$(md-search --version 2>/dev/null || echo 'present')"
    if [[ -n "${before}" && "${before}" == "${after}" ]]; then
      _ok "md-search already up to date (${after})"
    elif [[ -n "${before}" ]]; then
      _ok "md-search updated: ${before} → ${after}"
    else
      _ok "md-search installed: ${after}"
    fi
  else
    _error "bun add -g md-search failed — check network / npm registry access."
    return 1
  fi

  _ok "md-search update complete"
}

main
