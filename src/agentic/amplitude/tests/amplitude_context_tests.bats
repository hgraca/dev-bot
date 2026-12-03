#!/usr/bin/env bats
# =============================================================================
# src/agentic/amplitude/tests/amplitude_context_tests.bats
# The scout's use of Amplitude is instruction text, so these tests pin the
# contract the gather-context skill has to carry: the module switch, the server
# state, the third condition unique to this source (the task must point at
# analytics), and the read-only rule.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "${TEST_DIR}/../../../.." && pwd)"
  GATHER="${PROJECT_ROOT}/src/agentic/explore/skills/gather-context/SKILL.md"
  MODULE_SKILL="${PROJECT_ROOT}/src/agentic/amplitude/skills/amplitude/SKILL.md"
  DOCS="${PROJECT_ROOT}/src/agentic/amplitude/docs.md"
}

# ── gather-context ───────────────────────────────────────────────────────────

@test "gather-context checks the module switch and the server state inside the Amplitude step" {
  # A whole-file grep passes on steps 8 and 9, which carry the same command
  # block — so scope the assertion to step 10 or it stays green with the step
  # deleted.
  section="$(awk '/^### 10\. Search Amplitude/{f=1} /^### 11\./{f=0} f' "$GATHER")"
  [ -n "$section" ]
  run grep -qF -- '--key mcps' <<< "$section"
  assert_success
  run grep -qF -- '--key modules' <<< "$section"
  assert_success
  # The server key is regional: a bare `amplitude` never appears in `mcps`, so
  # the gate has to name the region-qualified key.
  run grep -qF 'amplitude-<region>' <<< "$section"
  assert_success
}

@test "gather-context requires an analytics angle, not just an enabled server" {
  # The third condition is what keeps an opt-in analytics source out of every
  # session that merely has the module switched on.
  run grep -qF 'only when the request or the keywords point at analytics' "$GATHER"
  assert_success
  # A task with no analytics angle skips silently — no empty report section.
  run grep -qF 'skips this step silently' "$GATHER"
  assert_success
}

@test "gather-context searches Amplitude read-only" {
  run grep -qF 'never create, update or delete a chart' "$GATHER"
  assert_success
  run grep -qF 'this step gathers context, it does not edit the organisation' "$GATHER"
  assert_success
}

@test "gather-context orients on the organisation before reading" {
  run grep -qF 'get_amplitude_context' "$GATHER"
  assert_success
  # Prose reflows, so match against a whitespace-normalised copy.
  flat="$(tr '\n' ' ' < "$GATHER")"
  # Another integration's tool names are not a contract.
  run grep -qF 'Do not assume a tool name from another Amplitude integration' <<< "$flat"
  assert_success
  run grep -qF 'devbot:amplitude' "$GATHER"
  assert_success
}

@test "gather-context reports matches, an empty result, and the omit case" {
  run grep -qF '## Amplitude' "$GATHER"
  assert_success
  run grep -qF 'No matching Amplitude content' "$GATHER"
  assert_success
  run grep -qF 'omit it otherwise' "$GATHER"
  assert_success
}

@test "gather-context separates an outage from an empty result" {
  # An unreachable server or a refused credential must never be reported as
  # "nothing in Amplitude about this".
  run grep -qF 'Amplitude search unavailable' "$GATHER"
  assert_success
  local flat
  flat="$(tr '\n' ' ' < "$GATHER")"
  run grep -qF 'Never let an outage or a missing credential be read as' <<< "$flat"
  assert_success
}

# ── module skill and docs ────────────────────────────────────────────────────

@test "the amplitude skill carries the module switch and its server gate" {
  run grep -qF 'Availability gate' "$MODULE_SKILL"
  assert_success
  run grep -qF -- '--key mcps' "$MODULE_SKILL"
  assert_success
  run grep -qF -- '--key modules' "$MODULE_SKILL"
  assert_success
  # The gate must resolve the regional key, not look for a bare `amplitude`.
  run grep -qF 'amplitude-<region>' "$MODULE_SKILL"
  assert_success
  run grep -qF 'ask the user whether to opt in' "$MODULE_SKILL"
  assert_success
  run grep -qF 'never edit the config silently' "$MODULE_SKILL"
  assert_success
}

@test "the amplitude skill explains the region, since a wrong one fails quietly" {
  run grep -qF 'amplitude.host' "$MODULE_SKILL"
  assert_success
  run grep -qF 'lists no projects' "$MODULE_SKILL"
  assert_success
}

@test "docs document the scout context-gathering use" {
  run grep -qF 'gather-context' "$DOCS"
  assert_success
  run grep -qF 'read-only' "$DOCS"
  assert_success
}
