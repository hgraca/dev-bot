#!/usr/bin/env bash
# Move herdr to the latest release and retire the wrapper older releases wrote.
#
# `devbot update` is where a machine still carrying the old rc block loses it,
# without a manual edit of ~/.bashrc.

set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

_herdr_main update
