#!/usr/bin/env bash
# =============================================================================
# src/agentic/cronbot/update.sh
# Re-registers the cron entry so an update cannot leave a stale path behind.
# =============================================================================

set -euo pipefail

# shellcheck source=./functions.sh
source "$(dirname "${BASH_SOURCE[0]}")/functions.sh"

main() {
  _info "cronbot — update"
  "$(dirname "${BASH_SOURCE[0]}")/install.sh"
}

main "$@"
