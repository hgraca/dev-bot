#!/usr/bin/env bash
# src/agentic/signoz/update.sh
# Refresh the SigNoz agent skills to their latest upstream version.
#
# The MCP server is not updated here: it runs inside the SigNoz stack, so its
# version moves with that stack rather than with a per-machine artifact.
#
# GATE: Requires npx.

set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

main() {
  echo
  _info "SigNoz (update)"

  # ── Retired local artifact ───────────────────────────────────────────────────
  # An install that predates the shared gateway still has storage/signoz/bin.
  # (The retired container is not touched here — `devbot down` removes it as an
  # orphan, under the session gate an install script cannot honour.)
  _signoz_remove_retired_binary

  # ── Skills ───────────────────────────────────────────────────────────────────
  # Always re-fetch (unlike install.sh, which skips when present) so an update
  # actually picks up upstream changes.
  _signoz_install_skills || _warn "SigNoz skills update skipped"

  _log "SigNoz MCP server runs in the SigNoz stack — its version follows that stack"
}

main
