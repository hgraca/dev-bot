#!/usr/bin/env bash
# ---
# description: Read the authoritative definition of a symbol (function, method, class) — the source body, not a guess at where it lives.
# ---
# =============================================================================
# src/agentic/codebase-index/tools/read-codebase-symbol.mcp.sh
# `read-codebase-symbol` — one verb of the codebase-index facade. The engine behind it
# (codebase-memory or opencodebase-index) is chosen by `codebase_index_provider`; this shim only declares
# the tool and hands the arguments to the dispatcher.
#
# Usage: devbot tool read-codebase-symbol <symbol> [--project <dir|name>]
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name": "read-codebase-symbol", "description": "Read the authoritative definition of a symbol (function, method, class) \u2014 the source body, not a guess at where it lives.", "parameters": {"type": "object", "properties": {"args": {"type": "array", "items": {"type": "string"}, "description": "CLI args: <symbol> [--project <dir|name>]"}}, "required": ["args"]}}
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

exec python3 "${SCRIPT_DIR}/codebase-index.py" "read-codebase-symbol" "$@"
