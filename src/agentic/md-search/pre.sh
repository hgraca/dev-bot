#!/usr/bin/env bash
# =============================================================================
# src/agentic/md-search/pre.sh
# Prerequisites check for the md-search module.
# Verifies the Bun runtime is available — md-search is a Bun package and runs
# its native ONNX embedding path in-process.
#
# Run by bin/install.sh and bin/update.sh — looped over all agentic modules.
# Idempotent — safe to re-run at any time.
#
# GATE: This module must work on Ubuntu, Fedora, and macOS.
# =============================================================================

set -euo pipefail

# shellcheck source=./functions.sh
source "$(dirname "${BASH_SOURCE[0]}")/functions.sh"

main() {
  _info "md-search — prerequisites"

  if command -v bun >/dev/null 2>&1; then
    _ok "Bun found: $(bun --version)"
  else
    _fatal "Bun not found. Install Bun first: https://bun.sh"
    exit 1
  fi

  _ok "md-search prerequisites check complete"
}

main "$@"
