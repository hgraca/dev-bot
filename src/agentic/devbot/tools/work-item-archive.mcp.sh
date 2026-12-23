#!/usr/bin/env bash
# ---
# description: Archive a finished or abandoned work-item root under memory/work/archive/YYYY/MM/, gating each --branch as landed and removing its worktree, containers and local branch first
# ---
# =============================================================================
# src/agentic/devbot/tools/work-item-archive.mcp.sh
# CLI wrapper for `work_item.py archive`.
#
# Usage:
#   work-item-archive.mcp.sh --root <path|name> --outcome done|abandoned \
#       [--branch <name> …] [--project <path|name>]
#
# Exit: 0 archived, 1 refused, 2 usage.
#
# Dependencies: python3, bash, git, gh, the devbot-cli project-for-path tool
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name":"work-item-archive","timeoutMs":1800000,"description":"Archive a work-item root from <devbot_dir>/memory/work/active/ to memory/work/archive/YYYY/MM/ and record the outcome on its backlog. Refuses a root not in active/ or an unknown outcome. Each --branch is gated as landed (clean worktree, pull request merged or merged into origin/<default>); an unlanded branch refuses the whole archive. A cleared branch has its worktree removed with its compose containers, volumes and networks, then its local ref deleted. --project is required in a polyrepo session only.","parameters":{"type":"object","properties":{"args":{"type":"array","items":{"type":"string"},"description":"CLI arguments: --root <path|name> --outcome done|abandoned [--branch <name>]… [--project <path|name>]."}},"required":["args"]}}
JSON
    exit 0
    ;;
esac

SOURCE="${BASH_SOURCE[0]}"
while [[ -L "$SOURCE" ]]; do
  DIR="$(cd -P "$(dirname "$SOURCE")" && pwd)"
  SOURCE="$(readlink "$SOURCE")"
  [[ "$SOURCE" != /* ]] && SOURCE="$DIR/$SOURCE"
done
SCRIPT_DIR="$(cd -P "$(dirname "$SOURCE")" && pwd)"

exec python3 "${SCRIPT_DIR}/work_item.py" archive "$@"
