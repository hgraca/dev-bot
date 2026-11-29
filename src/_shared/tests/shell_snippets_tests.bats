#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/shell_snippets_tests.bats
# The managed shell-block helpers a module uses to take back a shell FUNCTION it
# once rendered:
#
#   _devbot_shell_block_remove   — remove devbot's marked block, nothing else
#   _devbot_shell_function_strip — remove any definition of the function
#
# The property that matters: the machine keeps the block long after the release
# that shipped it, so a removal must take exactly our block and leave the rest of
# the file — every blank line included — byte-identical. A removal that eats the
# user's rc is worse than leaving a block behind.
#
# Run from project root:
#   bats src/_shared/tests/shell_snippets_tests.bats
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")" && pwd)"
  PROJECT_ROOT="$(cd "${TEST_DIR}/../../.." && pwd)"
  RC="${BATS_TEST_TMPDIR}/rc"

  source "${PROJECT_ROOT}/src/_shared/functions.sh"
}

# ── block remove ─────────────────────────────────────────────────────────────

# Seed a marked block the way an older release's renderer would have left it.
_seed_block() {
  local marker="${1:-demo}"
  printf '\n# >>> devbot:%s >>>\n%s() { echo one; }\n# <<< devbot:%s <<<\n' \
    "${marker}" "${marker}" "${marker}" >>"${RC}"
}

@test "remove drops the marked block and keeps the rest of the file" {
  printf 'export A=1\n' >"${RC}"
  _seed_block

  run _devbot_shell_block_remove "${RC}" demo

  assert_success
  run cat "${RC}"
  assert_output "export A=1"
}

@test "remove never creates a missing rc" {
  rm -f "${RC}"

  run _devbot_shell_block_remove "${RC}" demo

  assert_success
  [ ! -e "${RC}" ]
}

@test "remove is a no-op on a file with no block" {
  # Trailing blank lines are the tell: the rewrite normalises blanks, so a file
  # with none of our markers has to be bailed out of before it runs.
  printf 'export A=1\n\n\n' >"${RC}"
  cp "${RC}" "${BATS_TEST_TMPDIR}/first"

  run _devbot_shell_block_remove "${RC}" demo

  assert_success
  cmp -s "${BATS_TEST_TMPDIR}/first" "${RC}"
}

@test "remove leaves an unrelated devbot block alone" {
  printf 'export A=1\n' >"${RC}"
  _seed_block other
  cp "${RC}" "${BATS_TEST_TMPDIR}/first"

  run _devbot_shell_block_remove "${RC}" demo

  assert_success
  cmp -s "${BATS_TEST_TMPDIR}/first" "${RC}"
}

@test "remove refuses an unpaired marker instead of eating the rc" {
  printf 'x=1\n# >>> devbot:demo >>>\ndemo() { echo old; }\ny=2\n' >"${RC}"
  cp "${RC}" "${BATS_TEST_TMPDIR}/first"

  run _devbot_shell_block_remove "${RC}" demo

  assert_failure
  assert_output --partial "unpaired"
  cmp -s "${BATS_TEST_TMPDIR}/first" "${RC}"
}

@test "remove restores the file the block was added to" {
  printf 'export A=1\nexport B=2\n# >>> devbot:demo >>>\ndemo() { echo one; }\n# <<< devbot:demo <<<\n' >"${RC}"
  printf 'export A=1\nexport B=2\n' >"${BATS_TEST_TMPDIR}/expected"

  run _devbot_shell_block_remove "${RC}" demo

  assert_success
  cmp -s "${BATS_TEST_TMPDIR}/expected" "${RC}"
}

@test "remove keeps an rc with no final newline without one" {
  # awk terminates every record, so the rewrite must restore the original EOF
  # state: a newline the user never had is a change outside the block.
  printf 'x=1\n# >>> devbot:demo >>>\ndemo() { :; }\n# <<< devbot:demo <<<\nz=2' >"${RC}"
  printf 'x=1\nz=2' >"${BATS_TEST_TMPDIR}/expected"

  run _devbot_shell_block_remove "${RC}" demo

  assert_success
  cmp -s "${BATS_TEST_TMPDIR}/expected" "${RC}"
}

@test "remove keeps the blank lines surrounding the block" {
  # The rc belongs to the user: a blank line above or below the block is not
  # ours to normalise away, and the trailing ones are the easiest to lose.
  printf 'x=1\n\n# >>> devbot:demo >>>\ndemo() { :; }\n# <<< devbot:demo <<<\n\n\n' >"${RC}"
  printf 'x=1\n\n\n\n' >"${BATS_TEST_TMPDIR}/expected"

  run _devbot_shell_block_remove "${RC}" demo

  assert_success
  cmp -s "${BATS_TEST_TMPDIR}/expected" "${RC}"
}

# ── foreign function strip ───────────────────────────────────────────────────

@test "strip removes a name() definition and keeps the rest" {
  cat >"${RC}" <<'EOF'
export PATH="$HOME/bin:$PATH"
# how to run it
demo() {
  echo hi
}
alias ll='ls -l'
EOF

  _devbot_shell_function_strip "${RC}" demo

  run cat "${RC}"
  assert_output --partial 'export PATH="$HOME/bin:$PATH"'
  assert_output --partial "alias ll='ls -l'"
  refute_output --partial "demo() {"
  refute_output --partial "echo hi"
}

@test "strip removes a 'function name {' definition" {
  cat >"${RC}" <<'EOF'
x=1
function demo {
  echo hi
}
y=2
EOF

  _devbot_shell_function_strip "${RC}" demo

  run cat "${RC}"
  assert_line --index 0 "x=1"
  assert_line --index 1 "y=2"
}

@test "strip removes a one-line definition" {
  printf 'x=1\ndemo() { echo hi; }\ny=2\n' >"${RC}"

  _devbot_shell_function_strip "${RC}" demo

  run cat "${RC}"
  assert_output "x=1
y=2"
}

@test "strip drops the marker comment an older installer left above the function" {
  cat >"${RC}" <<'EOF'
x=1
# setup.sh:demo-wrapper
demo() {
  echo old
}
y=2
EOF

  _devbot_shell_function_strip "${RC}" demo

  run cat "${RC}"
  assert_line --index 0 "x=1"
  assert_line --index 1 "y=2"
  refute_output --partial "setup.sh:demo-wrapper"
}

@test "strip keeps a comment that does not name devbot or the function" {
  cat >"${RC}" <<'EOF'
# global settings
demo() {
  echo old
}
EOF

  _devbot_shell_function_strip "${RC}" demo

  run cat "${RC}"
  assert_output --partial "# global settings"
}

@test "strip leaves another function and a mention of the name alone" {
  cat >"${RC}" <<'EOF'
demo() { echo mine; }
other() {
  echo other
}
command demo --flag
EOF

  _devbot_shell_function_strip "${RC}" demo

  run cat "${RC}"
  assert_output --partial "other() {"
  assert_output --partial "echo other"
  assert_output --partial "command demo --flag"
  refute_output --partial "echo mine"
}

@test "strip does not rewrite a file that has no final newline" {
  # awk adds a newline to the last record, which cmp reads as a change — the
  # strip would then rewrite an rc the function never appeared in.
  printf 'x=1' >"${RC}"
  cp "${RC}" "${BATS_TEST_TMPDIR}/first"

  _devbot_shell_function_strip "${RC}" demo

  cmp -s "${BATS_TEST_TMPDIR}/first" "${RC}"
}

@test "strip keeps the no-final-newline state of a file it edits" {
  printf 'x=1\ndemo() { echo one; }\nz=2' >"${RC}"
  printf 'x=1\nz=2' >"${BATS_TEST_TMPDIR}/expected"

  _devbot_shell_function_strip "${RC}" demo

  cmp -s "${BATS_TEST_TMPDIR}/expected" "${RC}"
}

@test "strip is a no-op when the function is absent" {
  printf 'x=1\n' >"${RC}"
  cp "${RC}" "${BATS_TEST_TMPDIR}/first"

  _devbot_shell_function_strip "${RC}" demo

  cmp -s "${BATS_TEST_TMPDIR}/first" "${RC}"
}
# ── the shapes a hand-rolled definition comes in ─────────────────────────────

@test "strip removes a definition whose closing brace carries a semicolon" {
  printf 'x=1\ndemo() { echo hi; };\ny=2\n' >"${RC}"

  _devbot_shell_function_strip "${RC}" demo

  run cat "${RC}"
  assert_output "x=1
y=2"
}

@test "strip removes a definition whose closing brace carries a comment" {
  printf 'x=1\ndemo() { echo hi; } # mine\ny=2\n' >"${RC}"

  _devbot_shell_function_strip "${RC}" demo

  run cat "${RC}"
  assert_output "x=1
y=2"
}

@test "strip removes a definition whose closing brace is indented" {
  printf 'x=1\ndemo() {\n  echo hi\n  }\ny=2\n' >"${RC}"

  _devbot_shell_function_strip "${RC}" demo

  run cat "${RC}"
  assert_output "x=1
y=2"
}

@test "strip keeps a body that holds a block of its own" {
  printf 'x=1\ndemo() {\n  if true; then\n    { echo in-block; }\n  fi\n}\ny=2\n' >"${RC}"

  _devbot_shell_function_strip "${RC}" demo

  run cat "${RC}"
  assert_output "x=1
y=2"
}

@test "strip leaves an unterminated definition alone and says so" {
  printf 'x=1\ndemo() {\n  echo hi\ny=2\n' >"${RC}"
  cp "${RC}" "${BATS_TEST_TMPDIR}/first"

  run _devbot_shell_function_strip "${RC}" demo

  assert_failure
  assert_output --partial "no matching closing brace"
  cmp -s "${BATS_TEST_TMPDIR}/first" "${RC}"
}

@test "strip counts braces through a quoted # without treating it as a comment" {
  # `#` inside quotes is data: cutting the line there would unbalance the brace
  # counter and report a definition that has a closing brace as unterminated.
  printf 'x=1\ndemo() { echo "a # b"; }\ny=2\n' >"${RC}"

  _devbot_shell_function_strip "${RC}" demo

  run cat "${RC}"
  assert_output "x=1
y=2"
}

@test "strip leaves a definition nested in a string alone" {
  printf 'x=1\nsketch() { echo "demo() { not a definition }"; }\ny=2\n' >"${RC}"

  _devbot_shell_function_strip "${RC}" demo

  run cat "${RC}"
  assert_output --partial 'sketch() { echo "demo() { not a definition }"; }'
}
