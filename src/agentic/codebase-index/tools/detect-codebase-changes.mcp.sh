#!/usr/bin/env bash
# ---
# description: Map a change to its blast radius — the symbols a diff touches and the callers that depend on them.
# ---
# =============================================================================
# src/agentic/codebase-index/tools/detect-codebase-changes.mcp.sh
# `detect-codebase-changes` — one verb of the codebase-index facade. The engine behind it
# (codebase-memory or opencodebase-index) is chosen by `codebase_index_provider`; this shim only declares
# the tool and hands the arguments to the dispatcher.
#
# Usage: devbot tool detect-codebase-changes [--depth <n>] [--direction inbound|outbound|both] [--project <dir|name>]
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name": "detect-codebase-changes", "description": "Map a change to its blast radius \u2014 the symbols a diff touches and the callers that depend on them.", "parameters": {"type": "object", "properties": {"args": {"type": "array", "items": {"type": "string"}, "description": "CLI args: [--depth <n>] [--direction inbound|outbound|both] [--project <dir|name>]"}}, "required": ["args"]}}
JSON
    exit 0
    ;;
esac

SOURCE="${BASH_SOURCE[0]}"
while [[ -L "${SOURCE}" ]]; do
  DIR="$(cd -P "$(dirname "${SOURCE}")" && pwd)"
  SOURCE="$(readlink "${SOURCE}")"
  [[ "${SOURCE}" != /* ]] && SOURCE="${DIR}/${SOURCE}"
done
SCRIPT_DIR="$(cd -P "$(dirname "${SOURCE}")" && pwd)"

exec python3 "${SCRIPT_DIR}/codebase-index.py" "detect-codebase-changes" "$@"
