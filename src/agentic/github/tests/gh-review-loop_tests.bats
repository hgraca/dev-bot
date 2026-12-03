#!/usr/bin/env bats
# =============================================================================
# src/agentic/github/tests/gh-review-loop_tests.bats
# Guards the Copilot review loop's contract, now owned by the
# `devbot:gh-review-loop` skill (it used to live in the auto-dev command):
# request after creation, verify from the timeline with an event-id cursor,
# fall back to the GraphQL mutation, poll on the documented cadence, reply in
# the fixed format, and finish by squashing and handing over the force-push.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "${TEST_DIR}/.." && pwd)"
  SKILL="${MODULE_DIR}/skills/gh-review-loop/SKILL.md"
  COMMAND="${MODULE_DIR}/commands/gh-review-loop.md"

  # Prose wraps: grep each assertion against one flattened line.
  SKILL_FLAT="${BATS_TEST_TMPDIR}/skill-flat.md"
  tr '\n' ' ' < "${SKILL}" | tr -s ' ' > "${SKILL_FLAT}"
}

@test "skill frontmatter names devbot:gh-review-loop" {
  [ -f "${SKILL}" ]
  grep -q '^name: devbot:gh-review-loop' "${SKILL}"
}

@test "command frontmatter names devbot:gh-review-loop" {
  [ -f "${COMMAND}" ]
  grep -q '^name: devbot:gh-review-loop' "${COMMAND}"
}

@test "command points at the loop and its adapter instead of carrying the mechanics" {
  grep -q 'devbot:review-loop` skill' "${COMMAND}"
  grep -q 'devbot:gh-review-loop` skill' "${COMMAND}"
  ! grep -q 'requestReviews' "${COMMAND}"
  ! grep -q 'pull_request_review_id' "${COMMAND}"
}

@test "skill defers the loop policy to devbot:review-loop" {
  grep -q 'devbot:review-loop' "${SKILL_FLAT}"
  # The generic rules live there, not here.
  ! grep -q 'one commit per finding' "${SKILL}"
  ! grep -q 'Pre-push' "${SKILL}"
}

@test "skill carries the review loop mechanics" {
  grep -q '@copilot' "${SKILL}"
  grep -q 'requestReviews' "${SKILL}"
  grep -q 'pull_request_review_id' "${SKILL}"
  grep -q '\*\*Review effort:\*\*' "${SKILL}"
}

@test "skill's non-Lite effort ask is answered by the unattended drivers" {
  # Asking for a Lite change mid-loop is a pause: the drivers that run with
  # nobody to answer record the level and carry on instead.
  grep -q 'ask the user to set Lite and re-request' "${SKILL_FLAT}"
  grep -q 'In an unattended run (`devbot:auto-dev`,' "${SKILL_FLAT}"
  grep -q 'devbot:full-review-loop' "${SKILL_FLAT}"
  grep -q 'name the level in the hand-over' "${SKILL_FLAT}"
}

@test "skill never requests the reviewer on PR creation" {
  grep -qi 'must never go on' "${SKILL_FLAT}"
  ! grep -q 'gh pr create --reviewer' "${SKILL}"
}

@test "review loop verifies a request registered by reading the timeline" {
  # Stable signals only: event names, the scoped login and the baseline timestamp.
  grep -q 'review_requested' "${SKILL}"
  grep -q 'copilot_work_started' "${SKILL}"
  # Scoped to the bot, so a human reviewer's request cannot pass for Copilot's.
  grep -q 'requested_reviewer.login == "Copilot"' "${SKILL}"
  # And the selected event must be newer than the cursor captured before the
  # request — an older round's event cannot satisfy the check.
  grep -q -- '-gt "${since:-0}"' "${SKILL}"
  grep -q 'issues/<pr>/timeline' "${SKILL}"
  # An event-id cursor, captured before the request: same-second timestamps
  # cannot reject a real request, and an older round's event cannot pass for it.
  grep -q 'since=' "${SKILL}"
  # --paginate runs --jq per page, so the per-page maxima are reduced here.
  grep -q -- '--paginate' "${SKILL}"
  grep -q 'sort -n' "${SKILL}"
  grep -q 'tail -1' "${SKILL}"
  cursor_line="$(grep -n 'since=' "${SKILL}" | cut -d: -f1 | head -1)"
  request_line="$(grep -n 'requestReviews' "${SKILL}" | cut -d: -f1 | head -1)"
  [ -n "${cursor_line}" ] && [ -n "${request_line}" ]
  [ "${cursor_line}" -lt "${request_line}" ]
}

@test "review loop requests through GraphQL and retries on a dropped request" {
  grep -q 'requestReviews' "${SKILL}"
  grep -q 'botIds' "${SKILL}"
  # Executable: declared variables, bound by `gh api graphql`.
  grep -q 'gh api graphql' "${SKILL}"
  grep -q 'mutation($pr: ID!, $bot: ID!)' "${SKILL}"
  grep -q -- '-f bot=' "${SKILL}"
  # The alias registers nobody, so it must never be offered as an instruction.
  # (`! grep` is exempt from `set -e`, so the status is asserted explicitly.)
  run grep -qF -- 'gh pr edit <pr> --add-reviewer' "${SKILL}"
  [ "${status}" -ne 0 ]
  # The request is the only path, and it is made before the timeline check.
  request_line="$(grep -n 'requestReviews' "${SKILL}" | cut -d: -f1 | head -1)"
  verify_line="$(grep -n '### Verify' "${SKILL}" | cut -d: -f1 | head -1)"
  [ -n "${request_line}" ] && [ -n "${verify_line}" ]
  [ "${request_line}" -lt "${verify_line}" ]
  # A dropped request is retried against the same mutation after re-recording.
  grep -q 'Re-record `since`' "${SKILL}"
  grep -q 'sleep 1' "${SKILL}"
}

@test "review loop replies succinctly and resolves each thread" {
  grep -q 'one to three bullet points only' "${SKILL_FLAT}"
  grep -q 'each line at most 72 characters' "${SKILL_FLAT}"
  grep -q 'no prose' "${SKILL_FLAT}"
  grep -q 'then resolve the thread' "${SKILL_FLAT}"
  grep -q 'in the same format' "${SKILL_FLAT}"
}

@test "the wait is one gh-pr-watch call, never a hand-rolled sleep loop" {
  grep -q 'gh-pr-watch' "${SKILL_FLAT}"
  grep -q -- '--no-request' "${SKILL_FLAT}"
  # The exit code is the answer, so the reader never parses the digest.
  grep -q 'exit code' "${SKILL_FLAT}"
  grep -q -- '--timeout 900' "${SKILL_FLAT}"
  # A sleep loop is the thing the tool exists to replace.
  ! grep -q 'sleep. PTY' "${SKILL_FLAT}"
}

@test "the wait contract covers every exit code and every number form" {
  grep -q 'a PR URL' "${SKILL_FLAT}"
  grep -q 'runtime failure' "${SKILL_FLAT}"
  grep -q 'never read as a timeout' "${SKILL_FLAT}"
  grep -q 'the arguments were wrong' "${SKILL_FLAT}"
  # A review with findings is its own exit code, not exit 0.
  grep -q 'a review arrived \*\*with findings\*\*' "${SKILL}"
  # The full code set, each on its own table row.
  for code in 5 0 3 4 7 1 2; do
    grep -qF "| \`${code}\`" "${SKILL}"
  done
}

@test "the MUST states one polling contract, not the retired one" {
  ! grep -q 'maximum of 60 checks per request' "${SKILL_FLAT}"
  grep -q 'call per review cycle' "${SKILL_FLAT}"
}

@test "the wait names the event transport and its fallback" {
  # Assert the Wait passage itself, not tokens that survive elsewhere in the
  # file: deleting the fallback clause must fail this test.
  wait_section="${BATS_TEST_TMPDIR}/wait-section.md"
  sed -n '/^### Wait$/,/^### Read$/p' "${SKILL}" | tr '\n' ' ' | tr -s ' ' >"${wait_section}"
  [ -s "${wait_section}" ]
  grep -q -- '--transport poll' "${wait_section}"
  grep -q 'bounded by `--interval`' "${wait_section}"
  grep -q 'an older gh, a non-`github.com` host' "${wait_section}"
  grep -q '`transport:` line says which happened' "${wait_section}"
}

@test "review loop gates on green required checks and mergeability" {
  # The gate is one gh-pr-watch call, not a hand-rolled poll.
  grep -q 'gh-pr-watch <pr> .*--until green' "${SKILL_FLAT}"
  grep -q 'every required check is green' "${SKILL_FLAT}"
  grep -q 'gh pr checks' "${SKILL}"
  grep -q -- '--required' "${SKILL}"
  # The pull request's own merge state, not only its checks.
  grep -q 'gh pr view' "${SKILL}"
  grep -q 'mergeable' "${SKILL}"
  grep -q 'mergeStateStatus' "${SKILL}"
  # A failing or pending check sends the loop back round; it never finishes it.
  grep -q 'return to \[Request\](#request)' "${SKILL_FLAT}"
  # Any fixup guard is red until the squash, by design — not a code failure.
  grep -q 'contains `fixup`' "${SKILL_FLAT}"
  # The one-shot read excludes the guard by name pattern, case-insensitively.
  grep -q 'test("fixup"; "i")' "${SKILL}"
}

@test "the CI gate runs before the squash, not after" {
  gate_line="$(grep -n '^### Gate' "${SKILL}" | cut -d: -f1)"
  finish_line="$(grep -n '^### Finish' "${SKILL}" | cut -d: -f1)"
  squash_line="$(grep -in 'squash the fixups' "${SKILL}" | cut -d: -f1 | tail -1)"
  [ -n "${gate_line}" ] && [ -n "${finish_line}" ] && [ -n "${squash_line}" ]
  [ "${gate_line}" -lt "${finish_line}" ]
  [ "${gate_line}" -lt "${squash_line}" ]
}

@test "review loop defers the finish to devbot:review-loop" {
  grep -q 'squash the fixups' "${SKILL_FLAT}"
  grep -q 'Never merge' "${SKILL_FLAT}"
  # The lease command belongs to the generic loop, not this adapter.
  ! grep -q 'push --force-with-lease' "${SKILL}"
}
