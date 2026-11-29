#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/mcp_ownership_tests.bats
# Tests for the MCP ownership record — the ledger a harness writes when it
# registers a key, and the one rule both harness resets prune through.
#
# opencode.jsonc is seeded once and then the project's own, so a key inside it
# may be dev-bot's or the project's, and its name proves nothing: a project can
# register its own server under a module's name. The record is what makes
# "remove exactly what we wrote" implementable. Ownership re-derived from a
# module's current declaration breaks the moment a release changes a URL.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")" && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../.." && pwd)"

  source "${PROJECT_ROOT}/src/_shared/functions.sh"

  PROJECT="$(mktemp -d)"
  SCRATCH="${PROJECT}"
  LEDGER="${PROJECT}/.opencode/.devbot-managed-mcps"
}

teardown() {
  # A test may hand the tree a read-only directory to force a write failure.
  chmod -R u+rwX "${SCRATCH}" 2>/dev/null || true
  rm -rf "${SCRATCH}"
}

# A remover stand-in: records the call and succeeds unless told to fail.
_fake_remove_ok() {
  printf '%s\n' "$1" >>"${SCRATCH}/removed"
  return 0
}

_fake_remove_fail() {
  printf '%s\n' "$1" >>"${SCRATCH}/removed"
  return 1
}

@test "the record lives beside the managed-deps record, under .opencode/" {
  run _devbot_managed_mcps_path "${PROJECT}"
  assert_success
  assert_output "${LEDGER}"
}

@test "a recorded key is owned, an unrecorded one is not" {
  _devbot_record_managed_entry "${PROJECT}" mcp devbot-tools

  run _devbot_managed_entry_is_recorded "${PROJECT}" mcp devbot-tools
  assert_success

  run _devbot_managed_entry_is_recorded "${PROJECT}" mcp kctl-demo
  assert_failure
}

@test "recording the same entry twice keeps one line" {
  _devbot_record_managed_entry "${PROJECT}" mcp devbot-tools
  _devbot_record_managed_entry "${PROJECT}" mcp devbot-tools

  run grep -cxF 'mcp:devbot-tools' "${LEDGER}"
  assert_success
  assert_output "1"
}

@test "an MCP key and a plugin of the same name are separate entries" {
  _devbot_record_managed_entry "${PROJECT}" plugin opencodebase-index

  run _devbot_managed_entry_is_recorded "${PROJECT}" mcp opencodebase-index
  assert_failure

  run _devbot_managed_entry_is_recorded "${PROJECT}" plugin opencodebase-index
  assert_success
}

@test "forgetting one entry leaves its neighbours" {
  _devbot_record_managed_entry "${PROJECT}" mcp one
  _devbot_record_managed_entry "${PROJECT}" mcp two
  _devbot_record_managed_entry "${PROJECT}" plugin three

  _devbot_forget_managed_entry "${PROJECT}" mcp two

  run _devbot_managed_entry_is_recorded "${PROJECT}" mcp two
  assert_failure
  run _devbot_managed_entry_is_recorded "${PROJECT}" mcp one
  assert_success
  run _devbot_managed_entry_is_recorded "${PROJECT}" plugin three
  assert_success
}

@test "pruning a recorded key removes it and drops the record" {
  _devbot_record_managed_entry "${PROJECT}" mcp kctl-demo

  run _devbot_prune_managed_entry "${PROJECT}" mcp opencode.jsonc k8s kctl-demo _fake_remove_ok
  assert_success

  run cat "${SCRATCH}/removed"
  assert_output "kctl-demo"

  run _devbot_managed_entry_is_recorded "${PROJECT}" mcp kctl-demo
  assert_failure
}

@test "pruning an unrecorded key removes nothing and says why" {
  run _devbot_prune_managed_entry "${PROJECT}" mcp opencode.jsonc k8s kctl-demo _fake_remove_ok
  assert_success

  assert [ ! -e "${SCRATCH}/removed" ]
  assert_output --partial "left MCP 'kctl-demo'"
  assert_output --partial "dev-bot did not register it"
}

@test "a project with no record yet keeps every entry (bootstrap)" {
  # The ledger is written by the run that registers a key, so an install that
  # predates it has none. Nothing proves ownership there, and guessing it would
  # delete the project's own server on the first reinit.
  run _devbot_prune_managed_entry "${PROJECT}" mcp opencode.jsonc mdctx mdctx _fake_remove_ok
  assert_success

  assert [ ! -e "${SCRATCH}/removed" ]
  assert_output --partial "left MCP 'mdctx'"
}

@test "a failed removal keeps the record so the next run retries" {
  _devbot_record_managed_entry "${PROJECT}" mcp kctl-demo

  run _devbot_prune_managed_entry "${PROJECT}" mcp opencode.jsonc k8s kctl-demo _fake_remove_fail
  assert_failure

  run _devbot_managed_entry_is_recorded "${PROJECT}" mcp kctl-demo
  assert_success
}

@test "an unreadable record proves nothing, so the entry stays" {
  [ "$(id -u)" -ne 0 ] || skip "root ignores file permissions"
  _devbot_record_managed_entry "${PROJECT}" mcp kctl-demo
  chmod 000 "${LEDGER}"

  run _devbot_prune_managed_entry "${PROJECT}" mcp opencode.jsonc k8s kctl-demo _fake_remove_ok
  assert_success
  assert_output --partial "left MCP 'kctl-demo'"
  assert [ ! -e "${SCRATCH}/removed" ]

  chmod 644 "${LEDGER}"
}

@test "a record that cannot be rewritten fails the prune, not succeeds" {
  # A record still naming a removed entry would claim a project entry created
  # later under that name, so an unwritable record is a failure, not a footnote.
  [ "$(id -u)" -ne 0 ] || skip "root ignores file permissions"
  _devbot_record_managed_entry "${PROJECT}" mcp kctl-demo
  _devbot_record_managed_entry "${PROJECT}" mcp context7
  chmod 555 "${PROJECT}/.opencode"

  run _devbot_prune_managed_entry "${PROJECT}" mcp opencode.jsonc k8s kctl-demo _fake_remove_ok
  assert_failure
  assert_output --partial "could not rewrite the MCP ownership record"
  refute_output --partial "removed MCP 'kctl-demo' (module disabled)"

  chmod 755 "${PROJECT}/.opencode"
  run _devbot_managed_entry_is_recorded "${PROJECT}" mcp kctl-demo
  assert_success
}
