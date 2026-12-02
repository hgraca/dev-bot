#!/usr/bin/env bash
# ---
# description: Wait a fixed duration, showing start and remaining time, then one wake-up line
# ---
# =============================================================================
# src/tools/devbot-cli/tools/wait.mcp.sh
# Wait a fixed duration in place of a hand-crafted `sleep`: print when it
# started, how long it will wait and how much time is left, then one wake-up
# line naming the title, the message and the time it waited.
#
# Run it on the harness's long-running channel — a background shell on opencode
# v2, a notify-on-exit PTY on v1 — so its exit notification wakes the agent
# instead of blocking the turn on a hand-rolled sleep loop.
#
# Usage:
#   wait.mcp.sh --title "deploy check" --message "check the run" --duration 5m
#   wait.mcp.sh --title "retry" --duration 30
#
# Duration accepts s, m and h suffixes or bare seconds, up to a 1h ceiling.
# Progress goes to stderr; the wake-up line goes to stdout.
#
# Exit codes: 0 completed   2 usage error   130 interrupted
# =============================================================================

set -euo pipefail

case "${1:-}" in
  mcp-meta)
    cat <<'JSON'
{"name":"wait","timeoutMs":3900000,"description":"Wait a fixed duration in place of a hand-crafted sleep. Prints when it started, how long it will wait and how much time is left to stderr — seen when the tool runs as a CLI on the harness's long-running channel — and returns one wake-up line on stdout naming the title, the message and the time it waited, which is all an MCP caller receives. Durations above 1h are refused.","parameters":{"type":"object","properties":{"args":{"type":"array","items":{"type":"string"},"description":"CLI args: --title <text> [--message <text>] --duration <30s|5m|1h|seconds, max 1h> [--interval <duration>]."}},"required":["args"]}}
JSON
    exit 0
    ;;
  -h | --help)
    sed -n '15,22p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
    exit 0
    ;;
esac

_error() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 2
}

# Render an integer number of seconds as 45s, 1m30s or 1h01m01s.
_fmt_duration() {
  local total="$1"
  if ((total < 60)); then
    printf '%ss' "$total"
  elif ((total < 3600)); then
    printf '%dm%02ds' $((total / 60)) $((total % 60))
  else
    printf '%dh%02dm%02ds' $((total / 3600)) $(((total % 3600) / 60)) $((total % 60))
  fi
}

# Parse 30s / 5m / 1h / bare seconds into an integer number of seconds.
_parse_duration() {
  local raw="$1"
  local num unit
  if [[ ! "$raw" =~ ^([0-9]+)([smh]?)$ ]]; then
    _error "invalid duration '$raw' (use 30s, 5m, 1h or seconds)"
  fi
  num="${BASH_REMATCH[1]}"
  unit="${BASH_REMATCH[2]}"
  while [[ "$num" == 0?* ]]; do num="${num#0}"; done
  # >10 digits overflows 64-bit arithmetic
  if ((${#num} > 10)); then
    _error "duration '$raw' exceeds the 1h ceiling"
  fi
  num=$((10#$num))
  case "$unit" in
    m) num=$((num * 60)) ;;
    h) num=$((num * 3600)) ;;
  esac
  printf '%s' "$num"
}

main() {
  local title="" message="" duration_raw="" interval_raw=""

  while (($#)); do
    case "$1" in
      --title | --message | --duration | --interval)
        [[ $# -ge 2 ]] || _error "$1 requires a value"
        case "$1" in
          --title) title="$2" ;;
          --message) message="$2" ;;
          --duration) duration_raw="$2" ;;
          --interval) interval_raw="$2" ;;
        esac
        shift 2
        ;;
      *)
        _error "unknown argument: $1"
        ;;
    esac
  done

  [[ -n "$title" ]] || _error "--title is required"
  [[ -n "$duration_raw" ]] || _error "--duration is required"
  message="${message:-$title}"
  [[ "$title" != *$'\n'* && "$title" != *$'\r'* ]] || _error "--title must be a single line"
  [[ "$message" != *$'\n'* && "$message" != *$'\r'* ]] || _error "--message must be a single line"

  local seconds
  seconds="$(_parse_duration "$duration_raw")"
  if ((seconds > 3600)); then
    _error "duration '${duration_raw}' exceeds the 1h ceiling"
  fi

  local interval
  if [[ -n "$interval_raw" ]]; then
    interval="$(_parse_duration "$interval_raw")"
    ((interval > 0)) || _error "--interval must be greater than zero"
  else
    interval=$((seconds / 10))
    if ((interval > 30)); then interval=30; fi
    if ((interval < 1)); then interval=1; fi
  fi

  local started=$SECONDS
  printf 'wait: "%s" — waiting %s (started %s)\n' \
    "$title" "$(_fmt_duration "$seconds")" "$(date '+%H:%M:%S')" >&2

  local remaining="$seconds"
  while ((remaining > 0)); do
    local chunk="$interval"
    if ((chunk > remaining)); then chunk="$remaining"; fi
    sleep "$chunk"
    remaining=$((remaining - chunk))
    if ((remaining > 0)); then
      printf 'wait: %s left\n' "$(_fmt_duration "$remaining")" >&2
    fi
  done

  local elapsed="$seconds"
  if ((seconds > 0)); then
    elapsed=$((SECONDS - started))
    # floor at planned: sleep must not under-report
    if ((elapsed < seconds)); then elapsed="$seconds"; fi
  fi
  printf 'wait done: "%s" — %s (waited %s)\n' "$title" "$message" "$(_fmt_duration "$elapsed")"
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
