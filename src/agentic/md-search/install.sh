#!/usr/bin/env bash
# =============================================================================
# src/agentic/md-search/install.sh
# Installs the md-search CLI (global Bun package `md-search`).
# - Skips when the md-search binary is already on PATH (idempotent, fast repeat runs)
# - No model download here: the local MiniLM model is fetched on first index
#
# GATE: This module must work on Ubuntu, Fedora, and macOS.
# =============================================================================

set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

# ── main ─────────────────────────────────────────────────────────────────────

main() {
  _info "md-search — install"

  if command -v md-search >/dev/null 2>&1; then
    _skip "md-search already installed: $(md-search --version 2>/dev/null || echo 'present')"
    _ok "md-search installation complete"
    return 0
  fi

  if ! command -v bun >/dev/null 2>&1; then
    _error "bun not found — cannot install md-search. Install Bun first: https://bun.sh"
    return 1
  fi

  _info "Installing md-search via bun (global)..."
  if bun add -g md-search >/dev/null 2>&1; then
    _ok "md-search installed: $(md-search --version 2>/dev/null || echo 'present')"
  else
    _error "bun add -g md-search failed — check network / npm registry access."
    return 1
  fi

  _ok "md-search installation complete"
}

main
