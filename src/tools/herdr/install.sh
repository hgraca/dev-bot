#!/usr/bin/env bash
# Install herdr and merge its config.
#
# Idempotent: an installed herdr is left alone, and the shell wrapper older
# releases rendered is retired from both rc files.

set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

_herdr_main install
