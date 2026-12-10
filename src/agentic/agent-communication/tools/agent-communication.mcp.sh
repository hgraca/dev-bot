#!/usr/bin/env bash
# ---
# description: Validate that an assistant message ends with a terminal status marker (markers defined by the devbot:agent-communication skill)
# ---
# =============================================================================
# src/agentic/agent-communication/tools/agent-communication.mcp.sh
# Validate that an assistant message ends with a terminal status marker.
# The canonical marker set lives in this module's skills/SKILL.md — keep
# MARKER_RE below in sync with it (the drift-guard test in tests/ enforces this).
#
# Usage:
#   agent-communication.mcp.sh --msg-file <path> [--require-wait]
#
# Exit codes:
#   0 — marker found (or no assistant message)
#   1 — marker missing
#   2 — file not found / parse error (including a payload that is neither a
#       message object nor an array of them, or a wait check that could not run)
#   3 — a turn-ender claim with no work behind it (--require-wait only)
#
# Parameters:
# - msg-file (string, required): path to a JSON message file to validate. It may
#   hold one session message object, or an array of them for a single turn —
#   evidence for a turn-ender is read across the whole turn.
# - require-wait (flag, optional): reject a turn-ender the message does not back.
#   [WAITING_FOR_PTY] needs a completed pty_spawn, or bash/shell with
#   background: true; [WAITING_FOR_SUBAGENT] needs a delegation call that did not
#   error — a subagent call, or a task/agent call run in the background.
#   The session.idle hook passes it; a text-only caller cannot judge the tool
#   parts and keeps marker-only semantics.
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name":"agent-communication","description":"Validate that an assistant message ends with a terminal status marker. The canonical marker set is defined by the devbot:agent-communication skill (its skills/SKILL.md). Pass --require-wait to also reject a turn-ender the message does not back: [WAITING_FOR_PTY] needs a completed pty_spawn or bash/shell with background: true, [WAITING_FOR_SUBAGENT] a delegation call that did not error. The --msg-file must contain a harness session-message JSON object, or an array of them for one turn (evidence is read across the turn), e.g. {\"info\":{\"role\":\"assistant\"},\"parts\":[{\"type\":\"text\",\"text\":\"...\"}]}.","parameters":{"type":"object","properties":{"args":{"type":"array","items":{"type":"string"},"description":"CLI args (e.g. --msg-file <path>)"}},"required":["args"]}}
JSON
    exit 0
    ;;
esac

# ── Parse args ───────────────────────────────────────────────────────────────

MSG_FILE=""
REQUIRE_WAIT=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --msg-file) MSG_FILE="$2"; shift 2 ;;
    --require-wait) REQUIRE_WAIT=1; shift ;;
    validate) shift ;;  # optional subcommand
    --help|-h)
      echo "Usage: agent-communication.mcp.sh --msg-file <path> [--require-wait]"
      echo "  Validate a JSON message file for terminal status markers. The file may"
      echo "  hold one message object, or an array of them for one turn."
      echo "  --require-wait: also reject a turn-ender the message does not back:"
      echo "  [WAITING_FOR_PTY] needs a started wait (a completed pty_spawn, or"
      echo "  bash/shell with background: true), [WAITING_FOR_SUBAGENT] a delegation"
      echo "  call that did not error (a subagent call, or a background task/agent"
      echo "  one). The session.idle hook passes it."
      exit 0
      ;;
    *) shift ;;
  esac
done

if [[ -z "$MSG_FILE" ]]; then
  echo "[agent-communication] --msg-file is required (or pass '-' to read from stdin)" >&2
  exit 2
fi

if ! command -v jq >/dev/null 2>&1; then
  echo "[agent-communication] jq is required but not installed" >&2
  exit 2
fi

# ── Read the message (from a file, or from stdin via '-' / '/dev/stdin') ─────
MSG_JSON=""
if [[ "$MSG_FILE" == "-" || "$MSG_FILE" == "/dev/stdin" ]]; then
  MSG_JSON="$(cat 2>/dev/null || true)"
elif [[ -r "$MSG_FILE" ]]; then
  MSG_JSON="$(cat "$MSG_FILE" 2>/dev/null || true)"
else
  echo "[agent-communication] Message file not found: ${MSG_FILE}" >&2
  exit 2
fi

# ── Validate ─────────────────────────────────────────────────────────────────

# An empty payload is not a parse error: there is simply nothing to validate.
if [[ -z "${MSG_JSON//[$' \t\n\r']/}" ]]; then
  echo "[agent-communication] OK — empty message, nothing to validate"
  exit 0
fi

# Check it's valid JSON
if ! printf '%s' "$MSG_JSON" | jq empty 2>/dev/null; then
  echo "[agent-communication] Invalid JSON in message" >&2
  exit 2
fi

# The payload is one message object, or the messages of one turn. Anything else
# makes every read below fail, which must be a parse error — never a finding
# against the agent, and never jq's own exit status leaking out of the contract.
SHAPE=$(printf '%s' "$MSG_JSON" | jq -r '
  def message:
    type == "object"
    and ((.info // {}) | type == "object")
    and ((.parts // []) | type == "array");
  if type == "object" then (if message then "ok" else "bad" end)
  elif type == "array" and all(.[]; message) then "ok"
  else "bad" end' 2>/dev/null) || SHAPE="bad"
if [[ "${SHAPE}" != "ok" ]]; then
  echo "[agent-communication] Message must be a JSON object, or an array of them for one turn" >&2
  exit 2
fi

# ── The turn a payload covers ────────────────────────────────────────────────
# A host writes one message per step, so a turn's tool calls and the text that
# ends it are never in the same message. Judging one message alone calls a real
# delegation unbacked. The turn is everything after the last user entry; a
# single message object is its own turn.
SCOPE_JQ='
def mrole: (.info.role // .role // "");
def scope:
  if type == "array" then
    . as $all
    | ([range(0; length) | select(($all[.] | mrole) == "user")] | last) as $u
    | (if $u == null then $all else $all[($u + 1):] end)
  else [.] end;
'

# Check role is assistant (skip non-assistant messages silently)
ROLE=$(printf '%s' "$MSG_JSON" | jq -r "${SCOPE_JQ} scope | last | mrole" 2>/dev/null) \
  || { echo "[agent-communication] Could not read the message's role" >&2; exit 2; }
if [[ "$ROLE" != "assistant" ]]; then
  echo "[agent-communication] OK — terminal marker found"
  exit 0
fi

# Extract text from parts and check for terminal marker
TEXT=$(printf '%s' "$MSG_JSON" \
  | jq -r "${SCOPE_JQ} [scope | last | .parts[]? | select(.type == \"text\") | .text // \"\"] | join(\"\n\")" 2>/dev/null) \
  || { echo "[agent-communication] Could not read the message's text" >&2; exit 2; }

# Some text anywhere in the turn: tells "nothing to validate" apart from "the
# turn carries text but not in the message that ends it".
TURN_TEXT=$(printf '%s' "$MSG_JSON" \
  | jq -r "${SCOPE_JQ} [scope[] | .parts[]? | select(.type == \"text\") | .text // \"\"] | join(\"\n\")" 2>/dev/null) \
  || { echo "[agent-communication] Could not read the turn's text" >&2; exit 2; }

# Empty or whitespace-only messages auto-pass (nothing to validate)
if [[ -z "${TEXT//[$' \t\n\r']/}" ]]; then
  if [[ -n "${TURN_TEXT//[$' \t\n\r']/}" ]]; then
    # A marker mid-turn is not a turn-ender: the claim leads the last line.
    echo "[agent-communication] Missing terminal marker. The turn's last message carries no text." >&2
    exit 1
  fi
  echo "[agent-communication] OK — empty message, nothing to validate"
  exit 0
fi

# ── Pull requests must be referenced by URL ─────────────────────────────────
# The rule lives in skills/SKILL.md ("Referencing pull requests"). It is checked
# here because density is exactly what makes an agent drop the URL for a number,
# and no amount of prose survives that pressure reliably.
PR_STATUS=0
PR_REFS=$(printf '%s' "$TEXT" | python3 -c '
import re, sys
text = sys.stdin.read()
# Fenced blocks legitimately contain bare numbers.
text = re.sub(r"```.*?```", "", text, flags=re.S)
if not re.search(r"\b(PRs?|pull[ -]requests?)\b", text, re.I):
    print("OK")
    raise SystemExit(0)
urls = {
    (m.group(1), m.group(2))
    for m in re.finditer(
        r"https://github\.com/([^/\s]+/[^/\s]+)/pull/(\d+)(?=[/?#\s)\]>.,;:!?]|$)", text
    )
}
refs = set()
for m in re.finditer(r"(?:([\w.-]+/[\w.-]+))?#(\d+)\b", text):
    # "issue #42" is not a pull request, so it needs no URL.
    before = text[max(0, m.start() - 12) : m.start()].lower()
    if re.search(r"issues?\s*$", before):
        continue
    refs.add((m.group(1) if m.group(1) else None, m.group(2)))
# A number only satisfies a reference from the same repository, so identically
# numbered PRs in two repositories cannot cover for each other.
missing = sorted(
    ("#" + number) if repo is None else (repo + "#" + number)
    for repo, number in refs
    if not any(
        number == url_number and (repo is None or repo.lower() == url_repo.lower())
        for url_repo, url_number in urls
    )
)
print("MISSING " + ", ".join(missing) if missing else "OK")
' 2>/dev/null) || PR_STATUS=$?

# A checker that cannot run must not read as "no PRs mentioned", or the rule
# silently turns itself off on a machine without python3.
if [[ "$PR_STATUS" -ne 0 || -z "$PR_REFS" ]]; then
  echo "[agent-communication] ERROR: the PR-reference check could not run" >&2
  exit 2
fi

case "$PR_REFS" in
  MISSING*)
    echo "[agent-communication] PRs must be referenced by URL, not by number: ${PR_REFS#MISSING }" >&2
    exit 1
    ;;
esac

# Keep in sync with the canonical marker table in skills/SKILL.md (drift-guard test enforces it).
MARKER_RE='\[(FINISHED|BLOCKED|NEEDS_INPUT|PARTIAL|WAITING_FOR_PTY|WAITING_FOR_SUBAGENT)\]'

# Strip trailing fenced block and extract last line. This runs before the
# marker check because the reported marker is the one the message ends on.
STRIPPED=$(echo "$TEXT" | python3 -c "
import sys, re
text = sys.stdin.read()
# Remove trailing fenced block at end
text = re.sub(r'\n\`\`\`[^\n]*\n?$', '', text)
print(text.rstrip())
" 2>/dev/null || echo "$TEXT")

LAST_LINE=$(echo "$STRIPPED" | grep -v '^\s*$' | tail -1)

# The terminal marker leads the last line: a bare `[FINISHED]` or
# `[BLOCKED] reason`. A marker quoted mid-body is not a status claim.
TERMINAL_MARKER=$(printf '%s' "$LAST_LINE" | grep -oE "^${MARKER_RE}" | tr -d '[]' || true)

# ── A turn-ender must be backed by the work it claims ────────────────────────
# Only a caller holding the message's tool parts can tell; hence --require-wait.
backed_parts() {
  local count
  # A failed read is not the absence of evidence: report "?" so the caller can
  # tell a broken check from a zero count and exit 2 instead of accusing the turn.
  count="$(printf '%s' "$MSG_JSON" | jq -r "${SCOPE_JQ} ${1}" 2>/dev/null)" || count=""
  [[ -n "${count}" ]] || count="?"
  printf '%s' "${count}"
}

if [[ "${REQUIRE_WAIT}" -eq 1 ]]; then
  case "${TERMINAL_MARKER}" in
    WAITING_FOR_PTY)
      STARTED=$(backed_parts '
        [scope[] | .parts[]?
          | select(.type == "tool")
          | select((.status // "completed") != "error")
          | select(
              .tool == "pty_spawn"
              or ((.tool == "bash" or .tool == "shell")
                  and (.background == true or .background == "true"))
            )] | length')
      [[ "${STARTED}" =~ ^[0-9]+$ ]] \
        || { echo "[agent-communication] ERROR: the wait check could not run" >&2; exit 2; }
      if [[ "${STARTED}" -eq 0 ]]; then
        echo "[agent-communication] [WAITING_FOR_PTY] claims a wait, but this message started no wait — spawn the PTY or the background job first, then end the turn on the marker" >&2
        # 3 lets a host nudge instead of only logging.
        exit 3
      fi
      ;;
    WAITING_FOR_SUBAGENT)
      # A v1 host blocks on `task`: the child returned before the turn ended,
      # so a delegation backs the claim only when it ran in the background.
      DELEGATED=$(backed_parts '
        [scope[] | .parts[]?
          | select(.type == "tool")
          | select((.status // "completed") != "error")
          | select(
              .tool == "subagent"
              or ((.tool == "task" or .tool == "agent")
                  and (.background == true or .background == "true"))
            )] | length')
      [[ "${DELEGATED}" =~ ^[0-9]+$ ]] \
        || { echo "[agent-communication] ERROR: the delegation check could not run" >&2; exit 2; }
      if [[ "${DELEGATED}" -eq 0 ]]; then
        echo "[agent-communication] [WAITING_FOR_SUBAGENT] claims a delegation, but this message delegated nothing — call the subagent first, then end the turn on the marker" >&2
        exit 3
      fi
      ;;
  esac
fi

if echo "$TEXT" | grep -qE "$MARKER_RE"; then
  echo "[agent-communication] OK — terminal marker found${TERMINAL_MARKER:+: ${TERMINAL_MARKER}}"
  exit 0
fi

echo "[agent-communication] Missing terminal marker. Last line: \"${LAST_LINE}\". Expected one of: ${MARKER_RE}" >&2
exit 1
