#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/fail_rows_tests.bats
# The audit gate's finding predicate (_fail_rows, ./fail_rows.sh).
#
# Two shapes must NOT count, each of which made a clean round read as one FAIL
# row on 2026-11-30: the healthcheck table's `FailingStreak: 0` cell, and the
# report's own `## Failures and notes` heading. The shapes that must count are
# pinned beside them, so narrowing the predicate cannot silently stop finding
# a real failure.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")" && pwd)"
  # shellcheck source=../fail_rows.sh
  source "${TEST_DIR}/../fail_rows.sh"

  REPORT="${BATS_TEST_TMPDIR}/report.md"
}

@test "a status cell that is FAIL/FAILED/FAILURE/FAIL-n is a finding" {
  cat >"${REPORT}" <<'EOF'
| Subsystem | Status | Evidence |
| --- | --- | --- |
| §7 Agents | **FAIL (1)** | delegation died |
| §3 Skills | FAILED | nothing loaded |
| §4 Tools  | FAILURE | 0 servers |
| §5 Memory | FAIL-2 | two probes |
EOF
  run _fail_rows "${REPORT}"
  assert_output "$(printf '%s\n' \
    '3: | §7 Agents | **FAIL (1)** | delegation died |' \
    '4: | §3 Skills | FAILED | nothing loaded |' \
    '5: | §4 Tools  | FAILURE | 0 servers |' \
    '6: | §5 Memory | FAIL-2 | two probes |')"
}

@test "a healthcheck cell mentioning FailingStreak is not a finding" {
  # The exact row that made round 2 read as one FAIL on an otherwise clean pair.
  cat >"${REPORT}" <<'EOF'
| Check | mdctx | codebase-memory |
| --- | --- | --- |
| Healthcheck | declared (MCP `initialize` probe, 30 s) — `Status: healthy`, `FailingStreak: 0` | same |
EOF
  run _fail_rows "${REPORT}"
  assert_output ""
}

@test "the report's own Failures and notes heading is not a finding" {
  cat >"${REPORT}" <<'EOF'
## Failures and notes (all findings, however small)

No FAILs.
EOF
  run _fail_rows "${REPORT}"
  assert_output ""
}

@test "a heading that states FAIL as its own word is a finding" {
  cat >"${REPORT}" <<'EOF'
## FAIL 2 — the MCP gateway never answered
EOF
  run _fail_rows "${REPORT}"
  assert_output "1: ## FAIL 2 — the MCP gateway never answered"
}

@test "a bold FAIL line is a finding" {
  cat >"${REPORT}" <<'EOF'
**FAIL** the reconciler never ran
EOF
  run _fail_rows "${REPORT}"
  assert_output "1: **FAIL** the reconciler never ran"
}

@test "a formatted status cell is still a status" {
  # A report may write the cell as a code span, in italics, or with a marker
  # before it. Anchoring too tightly would read those as a clean round — the
  # dangerous direction (review W3).
  cat >"${REPORT}" <<'EOF'
| Subsystem | Status | Evidence |
| --- | --- | --- |
| §3 Skills | `FAIL` | nothing loaded |
| §4 Tools  | *FAIL* | 0 servers |
| §5 Memory | ❌ FAIL | two probes |
| §6 Commands | Fail | registry empty |
EOF
  run _fail_rows "${REPORT}"
  assert_output "$(printf '%s\n' \
    '3: | §3 Skills | `FAIL` | nothing loaded |' \
    '4: | §4 Tools  | *FAIL* | 0 servers |' \
    '5: | §5 Memory | ❌ FAIL | two probes |' \
    '6: | §6 Commands | Fail | registry empty |')"
}

@test "a cell that only begins with the letters FAIL is not a status" {
  cat >"${REPORT}" <<'EOF'
| Check | FailingStreak | Failing since yesterday |
| --- | --- | --- |
| a | 0 | no |
EOF
  run _fail_rows "${REPORT}"
  assert_output ""
}

@test "a compound cell that mixes PASS with a FAIL token is a finding" {
  # "| Hooks | PASS + FAIL-1 |" reports a failure beside a pass; the gate must
  # not read it as clean (review B3).
  cat >"${REPORT}" <<'EOF'
| Subsystem | Status | Evidence |
| --- | --- | --- |
| Hooks | PASS + FAIL-1 | one of two probes dropped |
EOF
  run _fail_rows "${REPORT}"
  assert_output "3: | Hooks | PASS + FAIL-1 | one of two probes dropped |"
}

@test "a bold line whose FAIL is part of a longer word is not a finding" {
  # `**FAILs** were seen` is prose: FAIL is not a word there (review W3).
  cat >"${REPORT}" <<'EOF'
**FAILs** were seen in the log

**FAILURES** are listed below
EOF
  run _fail_rows "${REPORT}"
  assert_output ""
}

@test "a clean report yields nothing" {
  cat >"${REPORT}" <<'EOF'
# audit 05

| Subsystem | Status | Evidence |
| --- | --- | --- |
| §1 Wiring | PASS | links resolve |
| §2 Hooks  | PASS | formatters fired |
EOF
  run _fail_rows "${REPORT}"
  assert_output ""
}
