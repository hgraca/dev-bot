#!/usr/bin/env bats
# =============================================================================
# src/agentic/devteam/tests/agent_throwaway_containers_tests.bats
# Guards the rule that a throwaway container is removed once its purpose is
# served.
#
# A manual `docker run` left behind after its evidence is gathered keeps host
# ports and runs for hours, where it is mistaken for deployed work. The
# rule is fleet-wide — any agent can start one — and duplicated verbatim so
# one file cannot drift from the rest; the single home is the create-agent
# rule library. The label convention is what lets wrap-up tell a throwaway
# apart from a real service, so the shell strategy and reconcile-work are
# asserted against the same spelling.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")" && pwd)"
  ROOT="$(cd "${TEST_DIR}/../../../.." && pwd)"
  CREATE_AGENT="${ROOT}/src/agentic/self-improvement/skills/create-agent/SKILL.md"
  SHELL_STRATEGY="${ROOT}/src/agentic/dev/skills/shell-strategy/SKILL.md"
  RECONCILE="${ROOT}/src/agentic/memory/skills/reconcile-work/SKILL.md"
  FLAT="${BATS_TEST_TMPDIR}/flat"
}

# Prose wraps: hold one flattened line per file so a phrase can be asserted
# without caring where the line breaks fell.
_flat() { tr '\n' ' ' <"$1" | tr -s ' '; }

# The canonical throwaway-container rule every agent carries, verbatim.
_rule() {
  cat <<'RULE'
- **Remove a throwaway container when its purpose is served.** A `docker run` started for debugging or verification carries `--label com.devbot.throwaway=true --label com.devbot.root_session=${DEV_BOT_ROOT_SESSION_ID:-$DEV_BOT_SESSION_ID}`, and is removed with `docker rm -f` once its evidence is gathered (`--rm` covers one-shot runs) — wrap-up (`devbot:reconcile-work`) is the last resort for what a session left behind.
RULE
}

# Emit "<path>\t<hits>\t<heading>" for every agent carrying the rule: the
# closest markdown heading above the rule line.
_rule_headings() {
  python3 - "${ROOT}" "$(_rule)" <<'PYEOF'
import glob, os, re, sys

root, rule = sys.argv[1], sys.argv[2]
heading_re = re.compile(r"^(#{1,6}\s+.*|\*\*[^*]+\*\*)$")
for path in sorted(glob.glob(os.path.join(root, "src/agentic/*/agents/*.md"))):
    lines = open(path, encoding="utf-8", errors="replace").read().splitlines()
    hits = [i for i, line in enumerate(lines) if line == rule]
    heading = "-"
    if hits:
        for line in reversed(lines[:hits[0]]):
            if heading_re.match(line.strip()):
                heading = line.strip()
                break
    print(f"{os.path.relpath(path, root)}\t{len(hits)}\t{heading}")
PYEOF
}

@test "the create-agent library carries the canonical throwaway rule" {
  _flat "${CREATE_AGENT}" >"${FLAT}"
  run grep -qF -- "$(_rule)" "${FLAT}"
  assert_success
}

@test "every agent states the throwaway-container rule verbatim" {
  local agent
  for agent in "${ROOT}"/src/agentic/*/agents/*.md; do
    _flat "${agent}" >"${FLAT}"
    grep -qF -- "$(_rule)" "${FLAT}" \
      || fail "$(basename "${agent}") does not carry the canonical throwaway rule"
  done
}

@test "the throwaway rule sits under a MUST heading in every agent" {
  local rel hits heading bad=""
  while IFS=$'\t' read -r rel hits heading; do
    [[ "${hits}" == "1" ]] || bad+="${rel} (${hits} hits)\n"
    [[ "${heading}" == "## MUST" || "${heading}" == "**MUST**" ]] \
      || bad+="${rel} (under '${heading}')\n"
  done < <(_rule_headings)
  if [[ -n "${bad}" ]]; then
    printf 'Agents whose throwaway rule is misplaced:\n%b' "${bad}" >&2
    fail "the throwaway rule must be the one copy under a MUST heading"
  fi
}

@test "the throwaway rule names the removal point, the labels and the last resort" {
  local rule
  rule="$(_rule)"
  [[ "${rule}" == *'Remove a throwaway container when its purpose is served'* ]] \
    || fail "the rule must name the removal point"
  [[ "${rule}" == *'`devbot:reconcile-work`'*'last resort'* ]] \
    || fail "the rule must name wrap-up as the last resort"
  [[ "${rule}" == *'com.devbot.throwaway=true'* ]] \
    || fail "the rule must carry the throwaway label"
  [[ "${rule}" == *'com.devbot.root_session=${DEV_BOT_ROOT_SESSION_ID:-$DEV_BOT_SESSION_ID}'* ]] \
    || fail "the rule must carry the root session label"
}

@test "the throwaway scan covers the whole first-party fleet" {
  local files scanned
  files="$(cd "${ROOT}" && ls -1 src/agentic/*/agents/*.md | wc -l | tr -d ' ')"
  scanned="$(_rule_headings | wc -l | tr -d ' ')"
  [[ "${scanned}" == "${files}" ]] || fail "scanned ${scanned} of ${files} agent files"
  _rule_headings | grep -q '^src/agentic/devbot/agents/devbot.md	' || fail "scan missed devbot.md"
  _rule_headings | grep -q '^src/agentic/devteam/agents/reviewer.md	' || fail "scan missed reviewer.md"
}

@test "shell-strategy documents the throwaway lifecycle and label convention" {
  _flat "${SHELL_STRATEGY}" >"${FLAT}"
  run grep -qF '## Throwaway containers' "${FLAT}"
  assert_success
  run grep -qF 'com.devbot.throwaway=true' "${FLAT}"
  assert_success
  run grep -qF 'com.devbot.root_session=${DEV_BOT_ROOT_SESSION_ID:-$DEV_BOT_SESSION_ID}' "${FLAT}"
  assert_success
  run grep -qF 'docker rm -f' "${FLAT}"
  assert_success
  run grep -qF -- '--rm' "${FLAT}"
  assert_success
  run grep -qiF 'PTY inherits neither variable' "${FLAT}"
  assert_success
}

@test "reconcile-work sweeps this session's labelled throwaway containers" {
  _flat "${RECONCILE}" >"${FLAT}"
  run grep -qF 'label=com.devbot.throwaway=true' "${FLAT}"
  assert_success
  run grep -qF 'label=com.devbot.root_session=' "${FLAT}"
  assert_success
  run grep -qF 'DEV_BOT_ROOT_SESSION_ID' "${FLAT}"
  assert_success
  run grep -qF 'docker rm -f' "${FLAT}"
  assert_success
  run grep -qF 'removed throwaway container' "${FLAT}"
  assert_success
}

@test "reconcile-work reports another session's labelled container instead of removing it" {
  _flat "${RECONCILE}" >"${FLAT}"
  run grep -qiF 'reported, never removed' "${FLAT}"
  assert_success
  run grep -qF 'another session' "${FLAT}"
  assert_success
}

@test "reconcile-work treats an unlabelled container as unknown, never removed" {
  _flat "${RECONCILE}" >"${FLAT}"
  run grep -qiF 'Unlabelled containers are never' "${FLAT}"
  assert_success
}

@test "reconcile-work reports instead of matching an unknown session against an empty id" {
  _flat "${RECONCILE}" >"${FLAT}"
  run grep -qF '[ -n "$rid" ] && [ "$rroot" = "$rid" ] && continue' "${FLAT}"
  assert_success
  run grep -qF 'for id in $ids; do' "${FLAT}"
  assert_success
}

@test "the harnesses expose DEV_BOT_ROOT_SESSION_ID to the shell channel" {
  # The label's root variable must exist where the rule tells agents to use it:
  # both opencode adapters name it, and both inject it into a shell call.
  local file
  for file in "${ROOT}/src/harnesses/opencode/on-hooks-utils.ts" \
    "${ROOT}/src/harnesses/opencode-v2/on-hooks-utils.ts"; do
    _flat "${file}" >"${FLAT}"
    run grep -qF 'DEV_BOT_ROOT_SESSION_ID' "${FLAT}"
    assert_success
  done
  for file in "${ROOT}/src/harnesses/opencode/hooks/on-hooks.ts" \
    "${ROOT}/src/harnesses/opencode-v2/hooks/on-hooks.ts"; do
    _flat "${file}" >"${FLAT}"
    run grep -qF 'resolveRootSession' "${FLAT}"
    assert_success
  done
  _flat "${ROOT}/src/harnesses/opencode/hooks/on-hooks.ts" >"${FLAT}"
  run grep -qF 'ROOT_SESSION_ID_ENV' "${FLAT}"
  assert_success
}
