#!/usr/bin/env bash
# ---
# description: Force-push one branch, leased to the head you captured — the only force-push route an agent has, gated on workspace.allow_force_push and refusing the default branch
# ---
# =============================================================================
# src/agentic/git/tools/git-force-push.mcp.sh
# CLI wrapper for git-force-push.py — the sanctioned force-push.
#
# The shell guards block the force-push forms they know, and that stays true on
# purpose: a hand-typed force-push is unreviewable. This tool is the one route,
# and it carries three checks the caller cannot skip — the project's
# `workspace.allow_force_push` switch, a lease pinned to the head the caller
# captured (never a bare `--force`), and a refusal of the default branch.
#
# A successful push reports the branch and remote, the `git ls-remote` line the
# push destination now holds, and the head it names. `--silent` skips that and
# nothing else: failures keep reporting on stderr.
#
# Usage:
#   git-force-push.mcp.sh --cwd /path/to/worktree --expect <remote-head-sha>
#   git-force-push.mcp.sh --cwd <dir|name> --branch feat/x --expect <sha>
#   git-force-push.mcp.sh --cwd <dir|name> --branch feat/x --expect ''   # not yet pushed
#   git-force-push.mcp.sh --cwd <dir|name> --branch feat/x --expect <sha> --silent
#   git-force-push.mcp.sh --cwd <child> --session-root <polyrepo> --expect <sha>
#
# Exit: 0 pushed, 1 git failed, 2 usage, 3 config gate refused,
#       4 protected branch, 5 detached HEAD, 6 push destination unvalidatable.
#
# Dependencies: python3, git
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name":"git-force-push","description":"Force-push one branch, leased to the remote head you captured, refusing the repository's default branch. Refused unless the owning project sets workspace.allow_force_push to true — the only force-push route an agent has, since the shell guards block the hand-typed forms they know. --expect is required and takes git rev-parse <remote>/<branch>; pass '' when the branch is not pushed yet. Pass --cwd for a worktree, --branch to name the branch, --remote to override origin, and --session-root in a polyrepo session (the checkout the harness runs in) so the polyrepo's config governs the switch. On success it prints the branch and remote, the git ls-remote line the push destination now holds, and the remote head; pass --silent to suppress that report — failures still print on stderr. A remote named by URL is validated at the destination git rewrites it to, and refused when a pushInsteadOf makes that unknowable. Credentials in a URL are redacted from every message it prints.","parameters":{"type":"object","properties":{"args":{"type":"array","items":{"type":"string"},"description":"CLI args: --expect <sha|''> [--cwd <dir|name>] [--branch <name>] [--remote <name>] [--session-root <dir>] [--silent]"}},"required":["args"]}}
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

exec python3 "${SCRIPT_DIR}/git-force-push.py" "$@"
