#!/usr/bin/env bash
# =============================================================================
# src/agentic/amplitude/init.sh
# Register this project's Amplitude MCP server.
#
# Amplitude runs one hosted MCP server per data-residency region, so the URL is
# built from `amplitude.host` (project over global) and emitted as a harness-
# native dynamic manifest rather than declared in a canonical mcp.json. The
# server is named `amplitude-<region>`, not `amplitude`: opencode stores MCP
# authentication per server name, so two projects on different regions would
# otherwise share — and overwrite — a single credential.
#
# The module switch is the server's only on/off.
#
# Usage:
#   init.sh                    # init in current directory
#   init.sh /path/to/project   # init in specified project
#
# GATE: Must work on Ubuntu, Fedora, and macOS.
# =============================================================================

set -euo pipefail

MODULE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEV_BOT_ROOT="${DEV_BOT_ROOT:-$(cd "${MODULE_DIR}/../../.." && pwd)}"
export DEV_BOT_ROOT

# shellcheck source=./functions.sh
source "${MODULE_DIR}/functions.sh"

PROJECT_DIR="$(cd "${1:-$(pwd)}" && pwd)"
GLOBAL_CONFIG="${DEV_BOT_ROOT}/.devbot.global.jsonc"
PROJECT_CONFIG="$(_devbot_project_config_path "${PROJECT_DIR}")"
READER="${MODULE_DIR}/../../_shared/read_jsonc.py"

PREFIX="amplitude"
DEFAULT_HOST="us"
# The region decides which host holds the organisation's data. The wrong one
# does not error: OAuth fails and the client lists no projects at all.
EU_URL="https://mcp.eu.amplitude.com/mcp"
US_URL="https://mcp.amplitude.com/mcp"

# ── helpers ───────────────────────────────────────────────────────────────────

# One value of the `amplitude` config object. The project's value wins; the
# global one is the fallback.
_amplitude_config() {
  local key="$1" cfg value
  for cfg in "${PROJECT_CONFIG}" "${GLOBAL_CONFIG}"; do
    [[ -f "${cfg}" ]] || continue
    value="$(python3 "${READER}" "${cfg}" "${PREFIX}" 2>/dev/null |
      AMPLITUDE_KEY="${key}" python3 -c '
import json, os, sys
try:
    data = json.load(sys.stdin)
except Exception:
    data = None
value = data.get(os.environ["AMPLITUDE_KEY"]) if isinstance(data, dict) else None
if isinstance(value, str) and value:
    print(value)
' 2>/dev/null || true)"
    if [[ -n "${value}" ]]; then
      printf '%s' "${value}"
      return 0
    fi
  done
  return 0
}

# Nothing to register: drop every group this module published, then let the
# harness retire the manifests it generated from them.
_amplitude_retire() {
  _devbot_prune_runtime_mcp "${PROJECT_DIR}" "${PREFIX}"
  _devbot_apply_runtime_mcps "${PROJECT_DIR}"
}

# The MCP URL for a region name; non-zero when the name is not one Amplitude
# runs, so a typo retires the server instead of pointing it at nothing.
_amplitude_region_url() {
  case "$1" in
    eu) printf '%s' "${EU_URL}" ;;
    us) printf '%s' "${US_URL}" ;;
    *) return 1 ;;
  esac
}

# Publish the server canonically; the selected harness applies it.
_amplitude_write_manifest() {
  local server="$1" url="$2"
  _devbot_prune_runtime_mcp "${PROJECT_DIR}" "${PREFIX}" "${server}"
  # Omit `enabled`: a def declaring one inherits the config's
  # stale value; the harness default decides.
  _devbot_publish_runtime_mcp "${PROJECT_DIR}" "${server}" \
    "$(jq -nc --arg s "${server}" --arg u "${url}" \
      '{($s): {type: "http", url: $u}}')" \
    && _devbot_apply_runtime_mcps "${PROJECT_DIR}"
}

# ── main ──────────────────────────────────────────────────────────────────────

if ! _devbot_module_enabled amplitude "${PROJECT_DIR}"; then
  _amplitude_retire
  exit 0
fi

host="$(_amplitude_config host)"
[[ -n "${host}" ]] || host="${DEFAULT_HOST}"

if ! url="$(_amplitude_region_url "${host}")"; then
  _amplitude_retire
  _warn "amplitude — '${host}' is not a known region (set amplitude.host to 'us' or 'eu')"
  exit 0
fi

server="${PREFIX}-${host}"
_amplitude_write_manifest "${server}" "${url}"

_ok "amplitude — MCP server '${server}' registered (${host} region)"
