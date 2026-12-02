#!/usr/bin/env bats
# =============================================================================
# src/tools/devbot-cli/tests/wait_tests.bats
# Tests for the wait tool: parse a duration, print start / planned / remaining
# to stderr while waiting, then one wake-up line (title, message, elapsed) to
# stdout. The mcp-meta contract is exercised here too.
# =============================================================================

setup() {
  bats_require_minimum_version 1.5.0
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../../.." && pwd)"
  TOOL="${PROJECT_ROOT}/src/tools/devbot-cli/tools/wait.mcp.sh"
}

@test "mcp-meta declares the name wait and args-only parameters" {
  run bash "$TOOL" mcp-meta
  assert_success
  printf '%s' "$output" | python3 -c '
import json, sys
meta = json.load(sys.stdin)
assert meta["name"] == "wait", meta.get("name")
assert meta["description"].strip(), "description is empty"
props = (meta.get("parameters") or {}).get("properties") or {}
assert list(props) == ["args"], sorted(props)
assert props["args"]["type"] == "array", props["args"].get("type")
'
}

@test "the duration parser accepts s, m, h and bare seconds" {
  # shellcheck source=/dev/null
  source "$TOOL"
  assert_equal "$(_parse_duration 30s)" 30
  assert_equal "$(_parse_duration 2m)" 120
  assert_equal "$(_parse_duration 1h)" 3600
  assert_equal "$(_parse_duration 45)" 45
}

@test "the duration formatter renders seconds, minutes and hours" {
  # shellcheck source=/dev/null
  source "$TOOL"
  assert_equal "$(_fmt_duration 0)" "0s"
  assert_equal "$(_fmt_duration 45)" "45s"
  assert_equal "$(_fmt_duration 90)" "1m30s"
  assert_equal "$(_fmt_duration 300)" "5m00s"
  assert_equal "$(_fmt_duration 3661)" "1h01m01s"
}

@test "leading-zero durations are decimal, not octal" {
  # shellcheck source=/dev/null
  source "$TOOL"
  assert_equal "$(_parse_duration 08s)" "8"
  assert_equal "$(_parse_duration 08m)" "480"
}

@test "an oversized duration is refused without overflowing" {
  run --separate-stderr bash "$TOOL" --title t --duration "$(printf '9%.0s' {1..120})h"
  assert_equal "$status" 2
  [[ "$stderr" == *"ERROR:"* ]] || fail "expected an ERROR line (stderr: $stderr)"
}

@test "a newline in the title or message is refused" {
  run --separate-stderr bash "$TOOL" --title $'a\nb' --duration 0s
  assert_equal "$status" 2
  [[ "$stderr" == *"ERROR:"* ]] || fail "expected an ERROR for a multi-line title"

  run --separate-stderr bash "$TOOL" --title t --message $'a\nb' --duration 0s
  assert_equal "$status" 2
  [[ "$stderr" == *"ERROR:"* ]] || fail "expected an ERROR for a multi-line message"
}

@test "a zero wait prints the banner to stderr and the wake-up to stdout" {
  run --separate-stderr bash "$TOOL" --title "deploy check" --message "check the run" --duration 0s
  assert_success
  [[ "$stderr" == *'wait: "deploy check" — waiting 0s'* ]] || fail "start banner missing (stderr: $stderr)"
  [[ "$stderr" == *'(started '* ]] || fail "start time missing (stderr: $stderr)"
  assert_equal "$output" 'wait done: "deploy check" — check the run (waited 0s)'
}

@test "omitting --message reuses the title in the wake-up" {
  run --separate-stderr bash "$TOOL" --title "deploy check" --duration 0s
  assert_success
  assert_equal "$output" 'wait done: "deploy check" — deploy check (waited 0s)'
}

@test "a one second wait lasts at least a second and reports it" {
  local started=$SECONDS
  run --separate-stderr bash "$TOOL" --title t --duration 1s
  assert_success
  (( SECONDS - started >= 1 )) || fail "the wait returned before a second passed"
  [[ "$output" =~ waited\ ([0-9]+)s ]] || fail "wake-up missing the elapsed wait (stdout: $output)"
  (( BASH_REMATCH[1] >= 1 )) || fail "elapsed under-reported (stdout: $output)"
}

@test "the final chunk clamps and the remaining line is printed" {
  run --separate-stderr bash "$TOOL" --title t --duration 3 --interval 2
  assert_success
  [[ "$stderr" == *'wait: 1s left'* ]] || fail "missing the remaining-time line (stderr: $stderr)"
  [[ "$output" == *'waited '* ]] || fail "missing the wake-up line (stdout: $output)"
}

@test "a duration above the one hour ceiling is refused" {
  run --separate-stderr bash "$TOOL" --title t --duration 2h
  assert_equal "$status" 2
  [[ "$stderr" == *"ERROR:"* ]] || fail "expected an ERROR line (stderr: $stderr)"
}

@test "an invalid duration exits 2 with an ERROR" {
  run --separate-stderr bash "$TOOL" --title t --duration 5x
  assert_equal "$status" 2
  [[ "$stderr" == *"ERROR:"* ]] || fail "expected an ERROR line (stderr: $stderr)"
}

@test "a missing --title exits 2 with an ERROR" {
  run --separate-stderr bash "$TOOL" --duration 0s
  assert_equal "$status" 2
  [[ "$stderr" == *"ERROR:"* ]] || fail "expected an ERROR line (stderr: $stderr)"
}
