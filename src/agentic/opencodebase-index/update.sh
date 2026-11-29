#!/usr/bin/env bash
# Update opencodebase-index module — rebuilds any missing or stale indices.
# Ollama model pull is handled by up.sh (run on `devbot up`).
#
# GATE: This module must work on Ubuntu, Fedora, and macOS.

set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

# ── main ─────────────────────────────────────────────────────────────────────

main() {
  _info "opencodebase-index — update"
  _check_python3

  if [[ ${#LOCAL_MODELS[@]} -gt 0 ]]; then
    _info "Ensuring local models for opencodebase-index..."
    _ensure_ollama_models_detached "${LOCAL_MODELS[@]}"
  fi

  _ok "opencodebase-index update complete"
}

main "$@"
