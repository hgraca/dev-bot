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

# Bun installs global bins under $BUN_INSTALL/bin (default ~/.bun/bin), while
# devbot's PATH carries ~/.local/bin — link the binary there so every consumer
# finds it (same pattern as _devbot_ensure_bun for bun itself).
_ensure_md_search_on_path() {
  command -v md-search >/dev/null 2>&1 && return 0
  local bin_dir="${BUN_INSTALL:-${HOME}/.bun}/bin"
  if [[ -x "${bin_dir}/md-search" ]]; then
    mkdir -p "${HOME}/.local/bin"
    ln -sf "${bin_dir}/md-search" "${HOME}/.local/bin/md-search"
    PATH="${HOME}/.local/bin:${PATH}"
    export PATH
  fi
  command -v md-search >/dev/null 2>&1
}

main() {
  _info "md-search — install"

  if command -v md-search >/dev/null 2>&1; then
    _skip "md-search already installed: $(md-search --version 2>/dev/null || echo 'present')"
    _ok "md-search installation complete"
    return 0
  fi

  if ! command -v bun >/dev/null 2>&1; then
    if ! _devbot_ensure_bun; then
      _error "bun not found — cannot install md-search. Install Bun first: https://bun.sh"
      return 1
    fi
  fi

  _info "Installing md-search via bun (global)..."
  if bun add -g md-search >/dev/null 2>&1; then
    if _ensure_md_search_on_path; then
      _ok "md-search installed: $(md-search --version 2>/dev/null || echo 'present')"
    else
      _error "md-search installed but not on PATH — add \${BUN_INSTALL:-$HOME/.bun}/bin to PATH"
      return 1
    fi
  else
    _error "bun add -g md-search failed — check network / npm registry access."
    return 1
  fi

  _ok "md-search installation complete"
}

main
