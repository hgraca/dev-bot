#!/usr/bin/env bats
# =============================================================================
# src/agentic/github/tests/docs-manifest_tests.bats
# Guards github/docs.md: its front matter is the only source the generated site
# reads, so a capability missing from it is invisible on /modules and every
# aggregate page, and one it names must resolve. The harness link farm globs
# skills/, so the manifest is the only registration that needs a test.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  MODULE="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
}

manifest_list() {
  sed -n "s/^$1:[[:space:]]*\[\(.*\)\][[:space:]]*\$/\1/p" "${MODULE}/docs.md" |
    tr ',' '\n' |
    sed 's/^[[:space:]]*//; s/[[:space:]]*$//; s/^"//; s/"$//' |
    sed '/^$/d' |
    sort
}

disk_skills() { for dir in "${MODULE}"/skills/*/; do basename "$dir"; done | sort; }
disk_commands() { for path in "${MODULE}"/commands/*.md; do basename "$path" .md; done | sort; }
disk_tools() { for path in "${MODULE}"/tools/*.mcp.sh; do basename "$path" .mcp.sh; done | sort; }

@test "the skills manifest matches the skills on disk" {
  run manifest_list skills
  assert_success
  assert_output "$(disk_skills)"
}

@test "the commands manifest matches the commands on disk" {
  run manifest_list commands
  assert_success
  assert_output "$(disk_commands)"
}

@test "the tools manifest matches the tools on disk" {
  run manifest_list tools
  assert_success
  assert_output "$(disk_tools)"
}
