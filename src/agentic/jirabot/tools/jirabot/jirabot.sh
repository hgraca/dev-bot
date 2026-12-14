#!/usr/bin/env bash
# src/agentic/jirabot/tools/jirabot/jirabot.sh
# Thin CLI wrapper — delegates to jirabot.ts via bun.
# description: Run one JiraBot tick, comment on a ticket, or clean up orphaned sessions.

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name":"jirabot","description":"Run one JiraBot tick, comment on a ticket, or clean up orphaned sessions","parameters":{"type":"object","properties":{"args":{"type":"array","items":{"type":"string"},"description":"CLI args: tick | cleanup | comment [--no-mention] [--ticket KEY] <text>"}},"required":["args"]}}
JSON
    exit 0
    ;;
esac

# Resolve symlinks where `readlink -f` exists; macOS/BSD has none.
_src="${BASH_SOURCE[0]}"
if command -v readlink >/dev/null 2>&1 && readlink -f "$_src" >/dev/null 2>&1; then
  _src="$(readlink -f "$_src")"
fi
SCRIPT_DIR="$(cd "$(dirname "$_src")" && pwd)"

exec bun run "${SCRIPT_DIR}/jirabot.ts" "$@"
