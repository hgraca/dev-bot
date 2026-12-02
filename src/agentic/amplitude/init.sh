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
# The server ships disabled (`amplitude.enabled`, default false): opencode keeps
# it wired but not started, so it is connected from the harness; claudecode
# omits a disabled server from .mcp.json, matching the per-server-enabled
# contract.
#
# The server is named `amplitude-<region>`, not `amplitude`: opencode stores MCP
# authentication per server name, so two projects on different regions would
# otherwise share — and overwrite — a single credential.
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
PROJECT_CONFIG="${PROJECT_DIR}/.devbot.project.jsonc"
READER="${MODULE_DIR}/../../_shared/read_jsonc.py"

PREFIX="amplitude"
DEFAULT_HOST="eu"
# The region decides which host holds the organisation's data. The wrong one
# does not error: OAuth fails and the client lists no projects at all.
EU_URL="https://mcp.eu.amplitude.com/mcp"
US_URL="https://mcp.amplitude.com/mcp"

# ── helpers ───────────────────────────────────────────────────────────────────

# One value of the `amplitude` config object. The project's value wins; the
# global one is the fallback. Booleans print as `true`/`false`.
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
if isinstance(value, bool):
    print("true" if value else "false")
elif isinstance(value, str) and value:
    print(value)
' 2>/dev/null || true)"
    if [[ -n "${value}" ]]; then
      printf '%s' "${value}"
      return 0
    fi
  done
  return 0
}

# Is the amplitude module itself turned off for this project?
_amplitude_module_disabled() {
  _devbot_get_disabled_modules "${PROJECT_DIR}" |
    jq -e --arg m "amplitude" 'index($m) != null' >/dev/null 2>&1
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

# Nothing to register: drop every group this module published, then let the
# harness retire the manifests it generated from them.
_amplitude_retire() {
  _devbot_prune_runtime_mcp "${PROJECT_DIR}" "${PREFIX}"
  _devbot_apply_runtime_mcps "${PROJECT_DIR}"
}

# Publish the server canonically; the selected harness applies it.
_amplitude_write_manifest() {
  local server="$1" url="$2" enabled="$3"
  _devbot_prune_runtime_mcp "${PROJECT_DIR}" "${PREFIX}" "${server}"
  _devbot_publish_runtime_mcp "${PROJECT_DIR}" "${server}" \
    "$(jq -nc --arg s "${server}" --arg u "${url}" --argjson e "${enabled}" \
      '{($s): {type: "http", url: $u, enabled: $e}}')" \
    && _devbot_apply_runtime_mcps "${PROJECT_DIR}"
}

# ── main ──────────────────────────────────────────────────────────────────────

if _amplitude_module_disabled; then
  _amplitude_retire
  exit 0
fi

host="$(_amplitude_config host)"
[[ -n "${host}" ]] || host="${DEFAULT_HOST}"

if ! url="$(_amplitude_region_url "${host}")"; then
  _amplitude_retire
  _warn "amplitude — '${host}' is not a known region (set amplitude.host to 'eu' or 'us')"
  exit 0
fi

enabled="$(_amplitude_config enabled)"
[[ "${enabled}" == "true" ]] || enabled="false"

server="${PREFIX}-${host}"
_amplitude_write_manifest "${server}" "${url}" "${enabled}"

if [[ "${enabled}" == "true" ]]; then
  _ok "amplitude — MCP server '${server}' registered (enabled, ${host})"
else
  _ok "amplitude — MCP server '${server}' registered (disabled, ${host}; connect it from the harness)"
fi
