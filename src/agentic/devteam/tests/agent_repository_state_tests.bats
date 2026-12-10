#!/usr/bin/env bats
# =============================================================================
# src/agentic/devteam/tests/agent_repository_state_tests.bats
# Guards the rules the agents carry about the state of the repositories they
# work in.
#
# Two rules with two deliberately different scopes:
#   - freshness — only the polyrepo orchestration agents (devbot, teamlead,
#     scout) own the decision to read a child and the delegation that follows
#     it; any other agent reaches a child through one of them, so teamlead
#     requires a subagent to run the check rather than repeating it everywhere.
#   - no unrequested merge — every agent, because any of them can run a command
#     that integrates branches, and the boundary must not depend on which one.
#
# A stale child poisons every conclusion drawn from it, and a merge nobody asked
# for cannot be undone by re-reading the diff afterwards.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  ROOT="$(cd "${TEST_DIR}/../../../.." && pwd)"
  DEVBOOT_AGENT="${ROOT}/src/agentic/devbot/agents/devbot.md"
  TEAMLEAD_AGENT="${ROOT}/src/agentic/devteam/agents/teamlead.md"
  SCOUT_AGENT="${ROOT}/src/agentic/devteam/agents/scout.md"
  POLYREPO_DOC="${ROOT}/docs/polyrepo-sessions.md"
  FLAT="${BATS_TEST_TMPDIR}/flat"
}

# Prose wraps: hold one flattened line per file so a phrase can be asserted
# without caring where the line breaks fell.
_flat() { tr '\n' ' ' <"$1" | tr -s ' '; }

# The one merge prohibition every agent carries, verbatim. Its single home is
# here: the agent files duplicate it on purpose, and this is what they are
# asserted against.
_merge_rule() {
  cat <<'RULE'
- **Never merge without the user's express request and their confirmation of that merge** — no `git merge`, no `gh pr merge`, no rebase-and-merge, whatever the reason. A merge removes the review boundary and cannot be undone by re-reading the diff: ask for that specific merge, naming source and target, and proceed only on an explicit yes. A `pull --ff-only` is not a merge.
RULE
}

@test "the polyrepo orchestration agents fetch origin before reading a child's code" {
  local file
  for file in "${DEVBOOT_AGENT}" "${TEAMLEAD_AGENT}" "${SCOUT_AGENT}"; do
    _flat "${file}" >"${FLAT}"
    run grep -qF 'fetch --prune origin' "${FLAT}"
    assert_success
  done
}

@test "the freshness rule compares the default branch against origin" {
  local file
  for file in "${DEVBOOT_AGENT}" "${TEAMLEAD_AGENT}" "${SCOUT_AGENT}"; do
    _flat "${file}" >"${FLAT}"
    run grep -qF 'origin/<default>' "${FLAT}"
    assert_success
  done
}

@test "the agents that may repair a checkout only fast-forward it" {
  local file
  for file in "${DEVBOOT_AGENT}" "${TEAMLEAD_AGENT}"; do
    _flat "${file}" >"${FLAT}"
    run grep -qF 'pull --ff-only' "${FLAT}"
    assert_success
  done
}

@test "the freshness rule states the conditions that make a pull safe" {
  local file
  for file in "${DEVBOOT_AGENT}" "${TEAMLEAD_AGENT}"; do
    _flat "${file}" >"${FLAT}"
    run grep -qiF 'checked out, clean and behind' "${FLAT}"
    assert_success
  done
}

@test "the freshness rule keeps its guardrails" {
  local file
  for file in "${DEVBOOT_AGENT}" "${TEAMLEAD_AGENT}"; do
    _flat "${file}" >"${FLAT}"
    run grep -qiF 'never force, never stash' "${FLAT}"
    assert_success
  done
}

@test "the freshness rule branches on the states it cannot repair, and says so" {
  local file
  for file in "${DEVBOOT_AGENT}" "${TEAMLEAD_AGENT}" "${POLYREPO_DOC}"; do
    _flat "${file}" >"${FLAT}"
    run grep -qiF 'report the behind-count' "${FLAT}"
    assert_success
    run grep -qiF 'dirty' "${FLAT}"
    assert_success
    run grep -qiF 'diverged' "${FLAT}"
    assert_success
  done
}

@test "the freshness rule names the fetch that leaves the count unknown" {
  # A failed fetch is the state where the read cannot be proven current; silence
  # about it lets the agent read the tree and believe it was verified.
  local file
  for file in "${DEVBOOT_AGENT}" "${TEAMLEAD_AGENT}" "${SCOUT_AGENT}" "${POLYREPO_DOC}"; do
    _flat "${file}" >"${FLAT}"
    run grep -qiF 'count unknown' "${FLAT}"
    assert_success
  done
}

@test "the read-only agent reports staleness instead of repairing the checkout" {
  _flat "${SCOUT_AGENT}" >"${FLAT}"
  run grep -qF 'report the staleness' "${FLAT}"
  assert_success
  run grep -qF 'push, pull, check out' "${FLAT}"
  assert_success
}

@test "no agent is told to pull a repository without --ff-only" {
  # The only pull form the rule allows is `pull --ff-only`. Any other spelling —
  # `git pull`, `git -C <owner> pull`, a bare `pull origin main` — can create a
  # merge commit, which is exactly what the neighbouring rule forbids.
  local file stripped
  for file in "${DEVBOOT_AGENT}" "${TEAMLEAD_AGENT}"; do
    stripped="$(sed -e 's/pull --ff-only/PULLSAFE/g' -e 's/pull requests*/PR/g' "${file}")"
    if printf '%s' "${stripped}" | grep -qE '(^|[^[:alnum:]_/-])pull([^[:alnum:]_/-]|$)'; then
      printf 'merge-capable pull in %s:\n%s\n' "${file}" \
        "$(printf '%s' "${stripped}" | grep -nE '(^|[^[:alnum:]_/-])pull([^[:alnum:]_/-]|$)')" >&2
      fail "${file} tells the agent to pull without --ff-only"
    fi
  done
}

@test "the polyrepo contract carries the freshness gate as a numbered step" {
  _flat "${POLYREPO_DOC}" >"${FLAT}"
  run grep -qF 'Check the project is current with origin before reading its code' "${FLAT}"
  assert_success
}

@test "every agent forbids a merge without an express request and confirmation" {
  # Any agent can run a command that integrates branches, so the boundary is
  # fleet-wide — and byte-identical, so one file cannot drift from the rest.
  local rule agent
  rule="$(_merge_rule)"
  for agent in "${ROOT}"/src/agentic/*/agents/*.md; do
    _flat "${agent}" >"${FLAT}"
    grep -qF -- "${rule}" "${FLAT}" \
      || fail "$(basename "${agent}") does not carry the canonical merge rule"
  done
}

@test "the canonical merge rule names the commands and what a confirmation needs" {
  local rule
  rule="$(_merge_rule)"
  [[ "${rule}" == *'git merge'* ]] || fail "the rule must name git merge"
  [[ "${rule}" == *'gh pr merge'* ]] || fail "the rule must name gh pr merge"
  [[ "${rule}" == *'naming source and target'* ]] || fail "a confirmation needs a source and target"
  [[ "${rule}" == *'proceed only on an explicit yes'* ]] || fail "the rule needs an explicit yes"
  [[ "${rule}" == *'`pull --ff-only` is not a merge'* ]] || fail "the fast-forward pull stays allowed"
}

@test "the merge scan covers the whole first-party fleet" {
  # Guards against an empty glob passing the test above vacuously.
  local files
  files="$(cd "${ROOT}" && ls -1 src/agentic/*/agents/*.md | wc -l | tr -d ' ')"
  [[ "${files}" -ge 12 ]] || fail "expected at least 12 agent files, found ${files}"
}
