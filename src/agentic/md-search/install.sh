#!/usr/bin/env bash
# =============================================================================
# src/agentic/md-search/install.sh
# Installs the md-search CLI (global Bun package `md-search`).
# - Skips the package install when the md-search binary is already on PATH
# - Predownloads the local embedding and reranker models so searches work offline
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
  local bin_dir="${BUN_INSTALL:-${HOME}/.bun}/bin"
  # Prefer the freshly installed Bun copy over an older binary earlier on PATH.
  if [[ -f "${bin_dir}/md-search" && -x "${bin_dir}/md-search" ]]; then
    mkdir -p "${HOME}/.local/bin"
    ln -sf "${bin_dir}/md-search" "${HOME}/.local/bin/md-search"
    PATH="${HOME}/.local/bin:${PATH}"
    export PATH
  fi
  command -v md-search >/dev/null 2>&1
}

main() {
  _info "md-search — install"

  local need_install=1
  if command -v md-search >/dev/null 2>&1; then
    if _devbot_md_search_version_ok; then
      _skip "md-search already installed: $(md-search --version 2>/dev/null || echo 'present')"
      need_install=0
    else
      _info "md-search $(md-search --version 2>/dev/null || echo unknown) is older than 0.4.0 — upgrading"
    fi
  fi

  if [[ "${need_install}" -eq 1 ]]; then
    if ! command -v bun >/dev/null 2>&1; then
      if ! _devbot_ensure_bun; then
        _error "bun not found — cannot install md-search. Install Bun first: https://bun.sh"
        return 1
      fi
    fi

    _info "Installing md-search via bun (global)..."
    if bun add -g md-search >/dev/null 2>&1; then
      if _ensure_md_search_on_path; then
        if ! _devbot_md_search_version_ok; then
          _error "md-search installed but is older than 0.4.0 — check the Bun registry / cache"
          return 1
        fi
        _ok "md-search installed: $(md-search --version 2>/dev/null || echo 'present')"
      else
        _error "md-search installed but not on PATH — add \${BUN_INSTALL:-$HOME/.bun}/bin to PATH"
        return 1
      fi
    else
      _error "bun add -g md-search failed — check network / npm registry access."
      return 1
    fi
  fi

  if ! _devbot_ensure_md_search_model; then
    _error "md-search models could not be prepared — check network access and the md-search configuration."
    return 1
  fi
  _ok "md-search models ready"

  _ok "md-search installation complete"
}

main
