#!/usr/bin/env bash
# =============================================================================
# src/agentic/netsuite/init.sh
# Register this project's NetSuite MCP server.
#
# NetSuite's AI Connector endpoint is per-account, so its URL is built from
# `netsuite.account_id` (project over global) and emitted as a harness-native
# dynamic manifest rather than declared in a canonical mcp.json. The server is
# named `netsuite-<account>`: opencode keys MCP auth by server name, so one
# account per name lets production and a sandbox coexist.
#
# The server ships disabled (`netsuite.enabled`, default false): opencode keeps
# it wired but not started, so it is connected from the harness; claudecode
# omits a disabled server from .mcp.json, matching the per-server-enabled
# contract.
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

PREFIX="netsuite"
URL_SUFFIX="suitetalk.api.netsuite.com/services/mcp/v1/all"
# The account host serves authorization-server metadata that declares
# `issuer: https://system.netsuite.com`. RFC 8414 §3.3 requires the issuer to
# equal the URL the document was fetched from, so plain discovery is rejected
# outright; naming the document is what gets a client past it.
METADATA_SUFFIX="suitetalk.api.netsuite.com/.well-known/oauth-authorization-server"

# ── helpers ───────────────────────────────────────────────────────────────────

# One value of the `netsuite` config object. The project's value wins; the
# global one is the fallback. Booleans print as `true`/`false`.
_netsuite_config() {
  local key="$1" cfg value
  for cfg in "${PROJECT_CONFIG}" "${GLOBAL_CONFIG}"; do
    [[ -f "${cfg}" ]] || continue
    value="$(python3 "${READER}" "${cfg}" "${PREFIX}" 2>/dev/null |
      NETSUITE_KEY="${key}" python3 -c '
import json, os, sys
try:
    data = json.load(sys.stdin)
except Exception:
    data = None
value = data.get(os.environ["NETSUITE_KEY"]) if isinstance(data, dict) else None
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

# Is the netsuite module itself turned off for this project?
_netsuite_module_disabled() {
  _devbot_get_disabled_modules "${PROJECT_DIR}" |
    jq -e --arg m "netsuite" 'index($m) != null' >/dev/null 2>&1
}

# NetSuite's account-specific hostname lowercases the ID and turns every
# underscore into a hyphen — the form Company Information shows keeps both.
_netsuite_normalize_account() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr '_' '-'
}

# Extra `netsuite.oauth` keys the manifest carries verbatim — `client_id`,
# `scope`, `redirect_uri`, and whatever indirection holds the secret
# (`{env:VAR}` / `{file:path}`). They cannot be derived: NetSuite's
# registration endpoint rejects every redirect URI, so the client is registered
# by hand and the redirect URI opencode has to send is the one that record
# pinned. The project's object wins; the global one is the fallback, and an
# explicit `{}` is a project override too — that is how a project clears
# inherited credentials instead of silently keeping another account's.
# `auth_server_metadata_url` is not part of this set: it is derived from the
# account, and letting configuration replace it would bring back the issuer
# mismatch this module emits it to avoid.
_netsuite_oauth_extra() {
  local cfg extra
  for cfg in "${PROJECT_CONFIG}" "${GLOBAL_CONFIG}"; do
    [[ -f "${cfg}" ]] || continue
    extra="$(python3 "${READER}" "${cfg}" "${PREFIX}" 2>/dev/null |
      python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    data = None
value = data.get("oauth") if isinstance(data, dict) else None
if isinstance(value, dict):
    print(json.dumps(value, sort_keys=True))
' 2>/dev/null || true)"
    if [[ -n "${extra}" ]]; then
      printf '%s' "${extra}"
      return 0
    fi
  done
  return 0
}

# Publish the server canonically; the selected harness applies it. The account
# URL is the only per-project input and the harness owns the shape.
_netsuite_write_manifests() {
  local server="$1" enabled="$2" url="$3" metadata="$4" extra
  extra="$(_netsuite_oauth_extra)"
  [[ -n "${extra}" ]] || extra='{}'
  _devbot_publish_runtime_mcp "${PROJECT_DIR}" "${server}" \
    "$(jq -nc --arg s "${server}" --arg u "${url}" --argjson e "${enabled}" \
      --arg m "${metadata}" --argjson x "${extra}" \
      '{($s): {type: "http", url: $u, enabled: $e,
               oauth: ($x + {auth_server_metadata_url: $m})}}')" \
    && _devbot_apply_runtime_mcps "${PROJECT_DIR}"
}

# Nothing to register: drop every group this module published, then let the
# harness retire the manifests it generated from them.
_netsuite_retire() {
  _devbot_prune_runtime_mcp "${PROJECT_DIR}" "${PREFIX}"
  _devbot_apply_runtime_mcps "${PROJECT_DIR}"
}

# ── main ──────────────────────────────────────────────────────────────────────

if _netsuite_module_disabled; then
  _netsuite_retire
  exit 0
fi

raw_account="$(_netsuite_config account_id)"

if [[ -z "${raw_account}" ]]; then
  _netsuite_retire
  _skip "netsuite — set netsuite.account_id in .devbot.global.jsonc (or .devbot.project.jsonc) to register the MCP server"
  exit 0
fi

if [[ ! "${raw_account}" =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]]; then
  _netsuite_retire
  _warn "netsuite — '${raw_account}' is not a valid NetSuite account ID (letters, digits, '-' and '_' only)"
  exit 0
fi

account="$(_netsuite_normalize_account "${raw_account}")"
server="${PREFIX}-${account}"
enabled="$(_netsuite_config enabled)"
[[ "${enabled}" == "true" ]] || enabled="false"

_devbot_prune_runtime_mcp "${PROJECT_DIR}" "${PREFIX}" "${server}"
_netsuite_write_manifests "${server}" "${enabled}" \
  "https://${account}.${URL_SUFFIX}" "https://${account}.${METADATA_SUFFIX}"

if [[ "${enabled}" == "true" ]]; then
  _ok "netsuite — MCP server '${server}' registered (enabled)"
else
  _ok "netsuite — MCP server '${server}' registered (disabled; connect it from the harness)"
fi
