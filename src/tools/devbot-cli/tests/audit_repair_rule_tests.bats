#!/usr/bin/env bats
# =============================================================================
# src/tools/devbot-cli/tests/audit_repair_rule_tests.bats
# The one exception to "an incomplete audit pair is a stop".
#
# A launcher that dies because runtime state in the audited tree cannot resolve
# inside the container (`.env`/`.kube`/`.certs` symlinked to an absolute host
# path) used to end a session that could have repaired it in one command. The
# rule is narrow on purpose: repair and re-run ONCE, and a stop is still a stop.
# Both carriers are pinned here, with their clauses, because a later edit that
# keeps the words but drops "once" or "second failure" is the defect this test
# exists for.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")" && pwd)"
  ROOT="$(cd "${TEST_DIR}/../../../.." && pwd)"
  RUNNER="${ROOT}/tests/test-project/full-audit.sh"
  COMMAND="${ROOT}/src/tools/devbot-cli/commands/audit-fix.md"
  AUDIT_MD="${ROOT}/src/tools/devbot-cli/commands/audit.md"
}

@test "the runner's header carries the repair-once exception" {
  run grep -c "re-run ONCE" "${RUNNER}"
  assert_success
  run grep -c "A second failure" "${RUNNER}"
  assert_success
  run grep -c "stop and report" "${RUNNER}"
  assert_success
  # The example must stay concrete: the case this was written from.
  run grep -c "\.env" "${RUNNER}"
  assert_success
}

@test "the fix command carries the same rule, and keeps the stop for everything else" {
  run grep -c "re-run the audit \*\*once\*\*" "${COMMAND}"
  assert_success
  run grep -c "keeps the stop rule" "${COMMAND}"
  assert_success
  # The exception covers the launch, never the reports.
  run grep -c "still has to land with no \`FAIL\` row" "${COMMAND}"
  assert_success
}

@test "the repair names the state it covers, not any failure" {
  # "Any failed launcher may be retried" would be the wrong rule: the class is
  # runtime state that cannot resolve inside the mount. One assertion per
  # carrier: a two-file grep exits 0 on a single match, which left the runner's
  # copy (whose sentence wraps) unverified.
  run grep -c "runtime state in the audited tree" "${RUNNER}"
  assert_output "1"
  run grep -c "cannot resolve inside the container" "${COMMAND}"
  assert_output "1"
}

@test "the audit cites the v2 hook decision instead of failing on it" {
  # Left unpinned, every round re-raises the decided absence as a FAIL row.
  run grep -c "ADRs/20261201112851-v2-declares-unported-v1-hooks.md" "${AUDIT_MD}"
  assert_output "1"
  run grep -c "verified, no change" "${AUDIT_MD}"
  assert_success
  run grep -c "never a FAIL row" "${AUDIT_MD}"
  assert_success
}
