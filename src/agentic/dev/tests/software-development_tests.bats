#!/usr/bin/env bats
# =============================================================================
# src/agentic/dev/tests/software-development_tests.bats
# Guards the skill's Workflows section (selection order, the check-in mandate,
# the two workflows) and its Commit Protocol delegation to git-commits.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  SKILL="$MODULE_DIR/skills/software-development/SKILL.md"
  # Prose wraps: grep each assertion against one flattened line.
  FLAT="$BATS_TEST_TMPDIR/skill-flat.md"
  tr '\n' ' ' < "$SKILL" | tr -s ' ' > "$FLAT"
}

@test "skill declares its frontmatter name" {
  run sed -n '1,4p' "$SKILL"
  assert_success
  assert_output --partial "name: devbot:software-development"
}

@test "workflows section sits between When to Apply and the stack table" {
  local when workflows stack
  when="$(grep -n '^## When to Apply' "$SKILL" | cut -d: -f1)"
  workflows="$(grep -n '^## Workflows' "$SKILL" | cut -d: -f1)"
  stack="$(grep -n '^## Stack-Specific Instructions' "$SKILL" | cut -d: -f1)"

  [ -n "$when" ] && [ -n "$workflows" ] && [ -n "$stack" ]
  [ "$when" -lt "$workflows" ]
  [ "$workflows" -lt "$stack" ]
}

@test "workflows are selected by user, then configuration, then the default" {
  local user config default
  user="$(grep -nF '**Explicit user instruction**' "$SKILL" | cut -d: -f1)"
  config="$(grep -nF '`workspace.workflow` in `.devbot.project.jsonc`' "$SKILL" | cut -d: -f1)"
  default="$(grep -nF 'the [Worktrees workflow](#worktrees-workflow) when no configuration names one' "$SKILL" | cut -d: -f1)"

  [ -n "$user" ] && [ -n "$config" ] && [ -n "$default" ]
  [ "$user" -lt "$config" ]
  [ "$config" -lt "$default" ]
}

@test "the workflow rule states the hard cut over the retired keys" {
  # The reader no longer honours a root `workflow` or `worktrees`; the skill
  # must say so, or an agent will look for keys that are never set.
  run grep -qF 'The retired root `workflow`' "$FLAT"
  assert_success

  run grep -qF '`devbot init` migrates them into the block' "$FLAT"
  assert_success
}

@test "every step ends with a check-in, non-interactive runs excepted" {
  run grep -qF 'Check in after every step' "$FLAT"
  assert_success

  run grep -qF 'ask the user whether to continue or change something' "$FLAT"
  assert_success

  run grep -qF 'devbot:auto-dev' "$FLAT"
  assert_success

  # Both drivers that run with nobody to answer skip the check-ins.
  run grep -qF 'devbot:full-review-loop' "$FLAT"
  assert_success
  run grep -qF 'the unattended drivers' "$FLAT"
  assert_success

  # A delegated subagent has no human to answer the check-in.
  run grep -qF 'a delegated subagent reports to its orchestrator' "$FLAT"
  assert_success
}

@test "the worktrees workflow is the first and the default" {
  local worktrees trunk
  worktrees="$(grep -n '^### Worktrees workflow' "$SKILL" | cut -d: -f1)"
  trunk="$(grep -n '^### Trunk workflow' "$SKILL" | cut -d: -f1)"

  [ -n "$worktrees" ] && [ -n "$trunk" ]
  [ "$worktrees" -lt "$trunk" ]

  run grep -qF 'The default. Each task gets its own branch in a linked worktree' "$FLAT"
  assert_success
}

@test "worktrees workflow carries a task to an open pull request without merging" {
  local needle
  for needle in \
    'worktree.sh create <branch>' \
    'when the assessment found the task already in a linked worktree' \
    'devbot:git-atomic-commits' \
    "the session's code reviewer" \
    'devbot:gh-create-pr' \
    'never merge it'; do
    run grep -qF "$needle" "$FLAT"
    assert_success
  done
}

@test "worktrees hand-back reports the pull request by its URL" {
  run grep -qF 'report the pull request and its URL (`devbot:gh-create-pr`)' "$FLAT"
  assert_success

  # ...and never by a bare number.
  run grep -qE '(PR|pull request) ?#[0-9]+' "$FLAT"
  assert_failure
}

@test "trunk workflow works on the default branch with no pull request, stopping before the push" {
  local needle
  for needle in \
    'Work directly on the default branch' \
    'There are no pull requests' \
    'No branch, no worktree, no pull request' \
    'The user gates the push to `origin/<default>`' \
    'you never push the default branch yourself'; do
    run grep -qF "$needle" "$FLAT"
    assert_success
  done
}

@test "branch-fallback-worktrees sits between worktrees and trunk and differs only in step 3" {
  local worktrees fallback trunk
  worktrees="$(grep -n '^### Worktrees workflow' "$SKILL" | cut -d: -f1)"
  fallback="$(grep -n '^### Branch-fallback-worktrees workflow' "$SKILL" | cut -d: -f1)"
  trunk="$(grep -n '^### Trunk workflow' "$SKILL" | cut -d: -f1)"
  [ -n "$fallback" ]
  [ "$worktrees" -lt "$fallback" ]
  [ "$fallback" -lt "$trunk" ]

  local needle
  for needle in \
    'Only step 3 differs' \
    'worktree.sh start <branch>' \
    'The tool decides, not you, whether the main checkout is busy' \
    'Should I open a new worktree for this task?' \
    'confirm `HEAD` is still the task'"'"'s branch' \
    'run `worktree.sh resume <branch>`' \
    'or `create <branch> --existing` after a busy `resume`'; do
    run grep -qF -- "$needle" "$FLAT"
    assert_success
  done
}

@test "the review-loop mechanics stay in devbot:review-loop, not the always-loaded skill" {
  run grep -qF 'devbot:review-loop' "$FLAT"
  assert_success

  run grep -qF "carries the loop's mechanics" "$FLAT"
  assert_success

  # The poll schedule belongs to devbot:gh-review-loop.
  run grep -qF '60 checks' "$SKILL"
  assert_failure

  # So does the resolution reply's format.
  run grep -qF 'one to three bullet points only' "$SKILL"
  assert_failure
}

@test "worktrees step 6 runs the remote loop by default and names the other-host rule" {
  local step6
  step6="$(awk '/^6\. \*\*Open the pull request/{on=1} on && /^7\. \*\*Hand back/{exit} on' "$SKILL" \
    | tr '\n' ' ' | tr -s ' ')"
  [ -n "$step6" ]

  printf '%s\n' "$step6" | grep -qiF 'by default'
  printf '%s\n' "$step6" | grep -qiF 'the human said so'
  printf '%s\n' "$step6" | grep -qF 'devbot:gh-review-loop'
  # Another host keeps the loop and changes only the mechanics — ask, never invent.
  printf '%s\n' "$step6" | grep -qiF 'another host'
  printf '%s\n' "$step6" | grep -qiF 'ask rather than invent'

  # The loop is no longer gated on an answer.
  run bash -c 'printf "%s\n" "$1" | grep -qiF "asks whether"' _ "$step6"
  [ "$status" -ne 0 ]
}

@test "commit protocol mandates git-commits before any message is worded" {
  local protocol load cadence checks
  protocol="$(grep -n '^## Commit Protocol' "$SKILL" | cut -d: -f1)"
  load="$(grep -nF 'Word no message before loading `devbot:git-commits`' "$SKILL" | cut -d: -f1)"
  cadence="$(grep -nF 'Commit after every completed, verifiable unit of work' "$SKILL" | cut -d: -f1)"
  checks="$(grep -nF 'Before committing, run the following' "$SKILL" | cut -d: -f1)"

  [ -n "${protocol}" ] && [ -n "${load}" ] && [ -n "${cadence}" ] && [ -n "${checks}" ]
  # Inside the section — and first in it, before the cadence and the checks.
  [ "${protocol}" -lt "${load}" ]
  [ "${load}" -lt "${cadence}" ]
  [ "${load}" -lt "${checks}" ]
}

@test "the message anatomy is delegated to git-commits, never restated here" {
  run grep -qF 'This section does not restate them' "$FLAT"
  assert_success
  run grep -qF 'Reading this file is not a substitute' "$FLAT"
  assert_success

  # The body shape belongs to devbot:git-commits alone: no headings, and no
  # message template in a fence.
  run grep -qE '^Problems:$' "$SKILL"
  assert_failure
  run grep -qE '^Solutions:$' "$SKILL"
  assert_failure
  run grep -qF 'fix(api): retry idempotent requests on 503' "$SKILL"
  assert_failure
}

@test "the transaction rule lives in the stack-independent message bus annex" {
  # A project that assigns a middleware list replaces the default, so the
  # answer must be read from configuration — never inferred.
  local annex
  annex="$(cd "$(dirname "$SKILL")" && pwd)/annexes/system-design/message-bus.md"

  run grep -qF 'never assume command and event handlers run inside a DB' "$FLAT"
  assert_success
  run grep -qF 'the framework or package default' "$FLAT"
  assert_success
  # The hub must point at the annex: the pointer is the only route to the rule.
  run grep -qF '`annexes/system-design/message-bus.md` carries the rule' "$FLAT"
  assert_success

  [ -f "$annex" ] || { echo "missing annex: $annex" >&2; return 1; }

  local needle
  for needle in \
    'MUST verify' \
    'A configured list may replace the default, or merge with it' \
    'Configured is not the same as wrapping' \
    'Dispatch-time and execution-time pipelines are different' \
    'already-open transaction may suppress the wrapper'; do
    run grep -qF "$needle" "$annex"
    assert_success
  done

  # It is technology-neutral: the package's keys and classes belong elsewhere.
  run grep -qF 'command_bus.' "$annex"
  assert_failure
  run grep -qF '<ORG>\MessageBus' "$annex"
  assert_failure
}

@test "the skill hub says how a namespaced id resolves and how to recover" {
  # The available-skills list advertises `devbot:<dir>`. Current builds load it
  # directly; an older 2.x answered "Unable to load skill" (anomalyco/opencode#64427).
  # The hub must say both, and name the recovery, so neither case is a blank.
  local needle
  for needle in \
    'Invoke a skill by its bare id' \
    'A skill'"'"'s id is its directory name' \
    'skill-name-resolver' \
    'retry once with the bare directory name' \
    'anomalyco/opencode#64427'; do
    run grep -qF "$needle" "$FLAT"
    assert_success
  done
}

@test "external documentation shows the Code Mode context7 call shape" {
  # A namespace's tools are indexed by their kebab-case MCP id; the camelCase
  # guess (`resolveLibraryId`) fails as an unknown tool.
  local needle
  for needle in \
    'tools.context7["resolve-library-id"]' \
    'tools.context7["query-docs"]' \
    'search({ namespace'; do
    run grep -qF "$needle" "$FLAT"
    assert_success
  done
}

@test "the commit protocol says --fixup takes no -m" {
  run grep -qF '`--fixup <sha>` takes no `-m`/`--message-file`' "$FLAT"
  assert_success
}

@test "the PHP message bus annex keeps the <ORG>/message-bus keys and defers the rule" {
  local annex
  annex="$(cd "$(dirname "$SKILL")" && pwd)/annexes/php/message-bus.md"
  [ -f "$annex" ] || { echo "missing annex: $annex" >&2; return 1; }

  local needle
  for needle in \
    'vendor/<ORG>/message-bus/config/message_bus.php' \
    'command_bus.async_middlewares.execution_middlewares' \
    'event_bus.execution_middlewares' \
    'transaction.max_nested_transactions' \
    'RequiresNestedDbTransaction' \
    '../system-design/message-bus.md'; do
    run grep -qF "$needle" "$annex"
    assert_success
  done
}
