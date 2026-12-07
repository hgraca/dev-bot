#!/usr/bin/env bash
# src/agentic/signoz/pre.sh
# Prerequisites check for the SigNoz module.
# Run automatically by bin/install.sh and bin/update.sh.
#
# Classification (see the PDR on prerequisite reporting):
#   - npx: manual, fatal — node/npm is not provisioned by this module.
#
# docker is no longer required: the MCP server runs inside the SigNoz stack and
# the harness connects to it over https, so nothing is started on this machine.

set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

_main() {
  _header_3 "SigNoz prerequisites"

  # Manual and required.
  _prereq_manual npx "npx (for installing agent skills)"
}

_main
