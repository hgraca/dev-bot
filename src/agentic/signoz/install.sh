#!/usr/bin/env bash
# src/agentic/signoz/install.sh
# Install SigNoz agent skills.
#
# The MCP server itself is not downloaded per machine and is not started here:
# it runs inside the SigNoz stack and the harness connects to it over https
# (see mcp.json), so there is no binary to fetch, no container to pull and no
# symlink to place.
#
# Idempotent — skips when the skills are already installed.
#
# GATE: Requires npx.

set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

STORAGE_DIR="$(_signoz_storage_dir)"
SKILLS_DIR="${STORAGE_DIR}/skills"

# ── Main ───────────────────────────────────────────────────────────────────────

main() {
  echo
  _info "SigNoz (observability MCP server + agent skills)"

  # ── Retired local artifact ───────────────────────────────────────────────────
  # An install that predates the shared gateway still has storage/signoz/bin.
  # (The retired container is not touched here — `devbot down` removes it as an
  # orphan, under the session gate an install script cannot honour.)
  _signoz_remove_retired_binary

  # ── Skills ───────────────────────────────────────────────────────────────────
  if [[ -d "${SKILLS_DIR}" ]] && [[ -n "$(ls -A "${SKILLS_DIR}" 2>/dev/null)" ]]; then
    _skip "SigNoz agent skills already installed (${SKILLS_DIR}/)"
  else
    _signoz_install_skills --if-missing || true
  fi

  _log "SigNoz MCP server runs in the SigNoz stack — see mcp.json for the endpoint"
}

main
