#!/usr/bin/env bash
# src/agentic/slackbot/tools/slackbot/slackbot.sh
# Thin CLI wrapper — delegates to slackbot.ts via bun.
# description: Run one SlackBot tick, or message the user about a scheduled task.

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name":"slackbot","description":"Run one SlackBot tick, or message the user about a scheduled task","parameters":{"type":"object","properties":{"args":{"type":"array","items":{"type":"string"},"description":"CLI args: tick | say [--ask --phase <phase>] <message>"}},"required":["args"]}}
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

exec bun run "${SCRIPT_DIR}/slackbot.ts" "$@"
