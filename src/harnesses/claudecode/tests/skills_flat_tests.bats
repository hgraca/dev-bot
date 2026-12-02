#!/usr/bin/env bats
# =============================================================================
# src/harnesses/claudecode/tests/skills_flat_tests.bats
# Tests for _link_claude_skills_flat()'s preservation of user custom skills:
#   - a real user skill dir in .claude/skills is migrated to devbot_dir/skills
#     BEFORE the flat rebuild (which drops .claude/skills), then flattened back
#   - dev-bot's own flat links (symlinked SKILL.md) are NOT migrated
#   - already-migrated skills are not duplicated on re-init (idempotent)
#   - name collisions: existing devbot_dir skill wins, user's kept as .bkp
#
# Uses the stripped-init + stubbed-functions sandbox pattern from init_tests.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "${TEST_DIR}/../../../.." && pwd)"

  SANDBOX_DIR="$(mktemp -d)"

  command -v python3 &>/dev/null || skip "python3 not installed"
}

teardown() {
  rm -rf "${SANDBOX_DIR}" 2>/dev/null || true
}

_setup_sandbox() {
  # Copy init.sh without the main body (from the '# ── main' header to EOF).
  sed '/^# ── main/,$d' "${PROJECT_ROOT}/src/harnesses/claudecode/init.sh" > "${SANDBOX_DIR}/init.sh"

  # Stub functions.sh — _link_claude_skills_flat needs the output helpers plus
  # _devbot_get_project_dir (defaults to .agents here).
  cat > "${SANDBOX_DIR}/functions.sh" <<'FUNCTIONS_EOF'
#!/usr/bin/env bash
_info() { echo "INFO: $*"; }
_ok()   { echo "OK: $*"; }
_skip() { echo "SKIP: $*"; }
_warn() { echo "WARN: $*"; }
_error() { echo "ERROR: $*" >&2; exit 1; }
_fatal() { echo "FATAL: $*" >&2; exit 1; }
_devbot_get_project_dir() { echo ".agents"; }
_devbot_get_disabled_modules() { echo "${_STUB_DISABLED:-[]}"; }
FUNCTIONS_EOF

  # init.sh sources DEV_BOT_ROOT/src/_shared/functions.sh — stub it too.
  mkdir -p "${SANDBOX_DIR}/src/_shared"
  cp "${SANDBOX_DIR}/functions.sh" "${SANDBOX_DIR}/src/_shared/functions.sh"

  mkdir -p "${SANDBOX_DIR}/.claude"
}

_run_flat() {
  export DEV_BOT_ROOT="${SANDBOX_DIR}"
  set -- "${SANDBOX_DIR}"
  source "${SANDBOX_DIR}/init.sh"
  _link_claude_skills_flat "${SANDBOX_DIR}"
}

# _add_user_skill <name>: create a real user skill dir (real SKILL.md).
_add_user_skill() {
  local name="$1"
  mkdir -p "${SANDBOX_DIR}/.claude/skills/${name}"
  printf '%s\n' "---" "name: ${name}" "---" "" "# ${name}" \
    > "${SANDBOX_DIR}/.claude/skills/${name}/SKILL.md"
}

# ── Preservation ────────────────────────────────────────────────────────────

@test "migrates a real user skill into .agents/skills and flattens it back" {
  _setup_sandbox
  _add_user_skill "my-skill"

  run _run_flat
  assert_success

  # original preserved in devbot_dir
  assert [ -f "${SANDBOX_DIR}/.agents/skills/my-skill/SKILL.md" ]
  # flattened back so Claude Code still sees it
  assert [ -L "${SANDBOX_DIR}/.claude/skills/my-skill/SKILL.md" ]
  assert [ "$(readlink "${SANDBOX_DIR}/.claude/skills/my-skill/SKILL.md")" \
    == "${SANDBOX_DIR}/.agents/skills/my-skill/SKILL.md" ]
}

@test "does not migrate dev-bot's own flat links (symlinked SKILL.md)" {
  _setup_sandbox
  # simulate a previous flat rebuild: symlinked SKILL.md pointing into the
  # sandbox DEV_BOT_ROOT (the same shape _link_skill_file creates)
  mkdir -p "${SANDBOX_DIR}/src/agentic/devbot/skills"
  printf '%s\n' "---" "name: devbot-skill" "---" "" "# Devbot" \
    > "${SANDBOX_DIR}/src/agentic/devbot/skills/SKILL.md"
  mkdir -p "${SANDBOX_DIR}/.claude/skills/devbot-skill"
  ln -s "${SANDBOX_DIR}/src/agentic/devbot/skills/SKILL.md" \
    "${SANDBOX_DIR}/.claude/skills/devbot-skill/SKILL.md"

  run _run_flat
  assert_success

  refute [ -e "${SANDBOX_DIR}/.agents/skills/devbot-skill" ]
}

@test "already-migrated skill is not duplicated on re-init" {
  _setup_sandbox
  # previous run: skill lives in .agents/skills (with the migration marker),
  # .claude/skills holds a flat link
  mkdir -p "${SANDBOX_DIR}/.agents/skills/my-skill"
  printf '%s\n' "---" "name: my-skill" "---" "" "# My skill" \
    > "${SANDBOX_DIR}/.agents/skills/my-skill/SKILL.md"
  touch "${SANDBOX_DIR}/.agents/skills/my-skill/.devbot-migrated"
  mkdir -p "${SANDBOX_DIR}/.claude/skills/my-skill"
  ln -s "${SANDBOX_DIR}/.agents/skills/my-skill/SKILL.md" \
    "${SANDBOX_DIR}/.claude/skills/my-skill/SKILL.md"

  run _run_flat
  assert_success

  # no .bkp duplicate of an already-migrated skill
  refute [ -e "${SANDBOX_DIR}/.agents/skills/my-skill.bkp" ]
  # flat link recreated
  assert [ -L "${SANDBOX_DIR}/.claude/skills/my-skill/SKILL.md" ]
}

# ── Collision policy ────────────────────────────────────────────────────────

@test "collision: existing devbot_dir skill wins, user's kept as .bkp" {
  _setup_sandbox
  mkdir -p "${SANDBOX_DIR}/.agents/skills/taken"
  echo "devbot skill" > "${SANDBOX_DIR}/.agents/skills/taken/SKILL.md"
  _add_user_skill "taken"

  run _run_flat
  assert_success

  # devbot's version untouched
  run cat "${SANDBOX_DIR}/.agents/skills/taken/SKILL.md"
  assert_output "devbot skill"
  # user's preserved as .bkp
  assert [ -f "${SANDBOX_DIR}/.agents/skills/taken.bkp/SKILL.md" ]
}

# ── Review findings ─────────────────────────────────────────────────────────

@test "F1: tool-placed real dir in .agents/skills (no marker) is not flattened as user content" {
  _setup_sandbox
  # dev-bot's own skill source under the sandbox src/ tree (step 3 flat-links it)
  mkdir -p "${SANDBOX_DIR}/src/agentic/graphify/skills"
  printf '%s\n' "---" "name: graphify" "---" "" "# Graphify" \
    > "${SANDBOX_DIR}/src/agentic/graphify/skills/SKILL.md"
  # a real dir placed by a tool (graphify-style), NOT migrated by step 1
  mkdir -p "${SANDBOX_DIR}/.agents/skills/graphify"
  printf '%s\n' "---" "name: graphify" "---" "" "# Graphify" \
    > "${SANDBOX_DIR}/.agents/skills/graphify/SKILL.md"

  run _run_flat
  assert_success

  # no spurious .bkp duplicate of dev-bot's own skill
  refute [ -e "${SANDBOX_DIR}/.claude/skills/graphify.bkp" ]
  # dev-bot flat link intact
  assert [ -L "${SANDBOX_DIR}/.claude/skills/graphify/SKILL.md" ]
}

@test "F2: flat collision with existing .bkp re-suffixes instead of aborting" {
  _setup_sandbox
  # dev-bot skill source under the sandbox src/ tree; its frontmatter name
  # collides with the migrated user skills below
  mkdir -p "${SANDBOX_DIR}/src/agentic/graphify/skills"
  printf '%s\n' "---" "name: taken" "---" "" "# Devbot taken" \
    > "${SANDBOX_DIR}/src/agentic/graphify/skills/SKILL.md"
  # two marked user skills with the same frontmatter name: the second occupies
  # the .bkp flat slot, so the first must re-suffix to .bkp.bkp
  mkdir -p "${SANDBOX_DIR}/.agents/skills/taken"
  printf '%s\n' "---" "name: taken" "---" "" "# User taken" \
    > "${SANDBOX_DIR}/.agents/skills/taken/SKILL.md"
  touch "${SANDBOX_DIR}/.agents/skills/taken/.devbot-migrated"
  mkdir -p "${SANDBOX_DIR}/.agents/skills/taken.bkp"
  printf '%s\n' "---" "name: taken" "---" "" "# User taken bkp" \
    > "${SANDBOX_DIR}/.agents/skills/taken.bkp/SKILL.md"
  touch "${SANDBOX_DIR}/.agents/skills/taken.bkp/.devbot-migrated"

  run _run_flat
  assert_success

  # both user skills flattened: devbot link at taken, users at .bkp and .bkp.bkp
  assert [ -L "${SANDBOX_DIR}/.claude/skills/taken.bkp/SKILL.md" ]
  assert [ -L "${SANDBOX_DIR}/.claude/skills/taken.bkp.bkp/SKILL.md" ]
}

@test "F3a: symlinked skill dir is dereferenced on migration and re-flattened" {
  _setup_sandbox
  # .claude/skills/my-skill is a symlink to a real dir elsewhere
  mkdir -p "${SANDBOX_DIR}/external/my-skill"
  printf '%s\n' "---" "name: my-skill" "---" "" "# My skill" \
    > "${SANDBOX_DIR}/external/my-skill/SKILL.md"
  mkdir -p "${SANDBOX_DIR}/.claude/skills"
  ln -s "${SANDBOX_DIR}/external/my-skill" "${SANDBOX_DIR}/.claude/skills/my-skill"

  run _run_flat
  assert_success

  # content copied as a REAL dir (dereferenced), not the symlink itself
  assert [ -d "${SANDBOX_DIR}/.agents/skills/my-skill" ]
  assert [ ! -L "${SANDBOX_DIR}/.agents/skills/my-skill" ]
  assert [ -f "${SANDBOX_DIR}/.agents/skills/my-skill/SKILL.md" ]
  # flattened back so Claude Code sees it
  assert [ -L "${SANDBOX_DIR}/.claude/skills/my-skill/SKILL.md" ]
}

@test "F3b: user skill with symlinked SKILL.md (not dev-bot's) is migrated with warning" {
  _setup_sandbox
  # real dir whose SKILL.md is a user-created symlink pointing OUTSIDE dev-bot
  # (external dir lives outside the sandbox DEV_BOT_ROOT)
  EXT_DIR="$(mktemp -d)"
  printf '%s\n' "---" "name: my-skill" "---" "" "# My skill" \
    > "${EXT_DIR}/SKILL.md"
  mkdir -p "${SANDBOX_DIR}/.claude/skills/my-skill"
  ln -s "${EXT_DIR}/SKILL.md" \
    "${SANDBOX_DIR}/.claude/skills/my-skill/SKILL.md"

  run _run_flat
  assert_success

  # migrated (not dropped), with a warning
  assert_output --partial "WARN"
  assert [ -f "${SANDBOX_DIR}/.agents/skills/my-skill/SKILL.md" ]
  rm -rf "${EXT_DIR}"
}

@test "F4: .bkp re-collision in step-1 migration re-suffixes instead of nesting/clobbering" {
  _setup_sandbox
  # devbot skill + existing .bkp backup + user skill with same name
  mkdir -p "${SANDBOX_DIR}/.agents/skills/taken"
  echo "devbot skill" > "${SANDBOX_DIR}/.agents/skills/taken/SKILL.md"
  mkdir -p "${SANDBOX_DIR}/.agents/skills/taken.bkp"
  echo "old backup" > "${SANDBOX_DIR}/.agents/skills/taken.bkp/SKILL.md"
  _add_user_skill "taken"

  run _run_flat
  assert_success

  # neither the devbot skill nor the old backup was clobbered
  run cat "${SANDBOX_DIR}/.agents/skills/taken/SKILL.md"
  assert_output "devbot skill"
  run cat "${SANDBOX_DIR}/.agents/skills/taken.bkp/SKILL.md"
  assert_output "old backup"
  # new user skill re-suffixed, stored as a proper sibling (not nested)
  assert [ -f "${SANDBOX_DIR}/.agents/skills/taken.bkp.bkp/SKILL.md" ]
  refute [ -d "${SANDBOX_DIR}/.agents/skills/taken.bkp/taken" ]
}

# ── Declared-module gate (audit-52 §9 FAIL) ──────────────────────────────────
# The external-module flatten must consult the gated .agents/skills tree, NOT
# the unconditional storage/external-agentic-modules mirror: a disabled module
# (react/svelte families) is cloned + mirrored but never wired into
# .agents/skills — its skills must not reach .claude/skills.

# ── T1.1: stale tool-placed skill copies pruned BEFORE the flatten ───────────
# The flatten migrates REAL .claude/skills dirs into .agents/skills and
# flattens them back every reinit — a CLI-installed duplicate (graphify-style)
# would re-register and churn .bkp suffixes forever. Module-declared prunes
# must run on BOTH farms first. Mechanism is covered by
# src/_shared/tests/prune-stale-skill-copies_tests.bats; here: the wiring.

@test "main: stale skill copies pruned on both skills farms before the flatten" {
  local init="${PROJECT_ROOT}/src/harnesses/claudecode/init.sh"

  local flat_line prune_claude_line prune_farm_line
  flat_line="$(grep -n '^_link_claude_skills_flat "\${PROJECT_DIR}"$' "${init}" | cut -d: -f1)"
  prune_claude_line="$(grep -n '^_prune_stale_skill_copies "\${PROJECT_DIR}/.claude/skills"$' "${init}" | cut -d: -f1)"
  prune_farm_line="$(grep -n '^_prune_stale_skill_copies ".*devbot_get_project_dir.*skills"$' "${init}" | cut -d: -f1)"

  [[ -n "${flat_line}" ]] || fail "flatten call not found in main"
  [[ -n "${prune_claude_line}" ]] || fail ".claude/skills prune not wired before flatten"
  [[ -n "${prune_farm_line}" ]] || fail "devbot skills-farm prune not wired before flatten"
  (( prune_claude_line < flat_line )) || fail "prune must run before the flatten"
  (( prune_farm_line < flat_line )) || fail "prune must run before the flatten"
}

@test "gate: external flatten only wires modules present in .agents/skills (disabled mirror module excluded)" {
  _setup_sandbox

  # The mirror holds BOTH a wired and a disabled module (unconditional clone).
  mkdir -p "${SANDBOX_DIR}/storage/external-agentic-modules/wired-ext/skill-a" \
           "${SANDBOX_DIR}/storage/external-agentic-modules/disabled-ext/skill-b"
  printf '%s\n' "---" "name: skill-a" "---" "" "# Skill A" \
    > "${SANDBOX_DIR}/storage/external-agentic-modules/wired-ext/skill-a/SKILL.md"
  printf '%s\n' "---" "name: skill-b" "---" "" "# Skill B" \
    > "${SANDBOX_DIR}/storage/external-agentic-modules/disabled-ext/skill-b/SKILL.md"

  # Wired tree: only wired-ext is symlinked under .agents/skills (the gate).
  mkdir -p "${SANDBOX_DIR}/.agents/skills"
  ln -s "${SANDBOX_DIR}/storage/external-agentic-modules/wired-ext" \
    "${SANDBOX_DIR}/.agents/skills/wired-ext"

  _run_flat

  [ -e "${SANDBOX_DIR}/.claude/skills/skill-a/SKILL.md" ] \
    || fail "wired external skill not flattened"
  if [[ -e "${SANDBOX_DIR}/.claude/skills/skill-b" || -e "${SANDBOX_DIR}/.claude/skills/skill-b.bkp" ]]; then
    fail "disabled module skill leaked into .claude/skills"
  fi
}

@test "external flatten accepts a skill shipped as an uppercase SKILL.MD" {
  # amplitude/builder-skills ships monitor-experiments/SKILL.MD. A
  # case-sensitive walk dropped it from the palette with no warning, so the
  # module promised a skill the harness never offered.
  _setup_sandbox

  mkdir -p "${SANDBOX_DIR}/storage/external-agentic-modules/ext/skill-upper"
  printf '%s\n' "---" "name: skill-upper" "---" "" "# Upper" \
    > "${SANDBOX_DIR}/storage/external-agentic-modules/ext/skill-upper/SKILL.MD"

  mkdir -p "${SANDBOX_DIR}/.agents/skills"
  ln -s "${SANDBOX_DIR}/storage/external-agentic-modules/ext" \
    "${SANDBOX_DIR}/.agents/skills/ext"

  _run_flat

  [ -e "${SANDBOX_DIR}/.claude/skills/skill-upper/SKILL.md" ] \
    || fail "uppercase SKILL.MD was not flattened"
}

# ── Internal-module gate (audit-80 FAIL-2) ───────────────────────────────────
# The dev-bot module walk had no enablement gate, so a disabled module's skills
# (aws, react, svelte, atlassian) reached the Skill palette.

# _add_module_skill <module> <skill-name>: a committed dev-bot module skill.
_add_module_skill() {
  local module="$1" name="$2"
  mkdir -p "${SANDBOX_DIR}/src/agentic/${module}/skills/${name}"
  printf '%s\n' "---" "name: ${name}" "---" "" "# ${name}" \
    > "${SANDBOX_DIR}/src/agentic/${module}/skills/${name}/SKILL.md"
}

@test "gate: internal flatten skips skills of disabled modules" {
  _setup_sandbox
  _add_module_skill "aws" "devbot:aws"
  _add_module_skill "devbot" "devbot:core"

  export _STUB_DISABLED='["aws"]'
  _run_flat

  [ -L "${SANDBOX_DIR}/.claude/skills/devbot:core/SKILL.md" ] \
    || fail "enabled module skill not flattened"
  if [[ -e "${SANDBOX_DIR}/.claude/skills/devbot:aws" ]]; then
    fail "disabled module skill leaked into .claude/skills"
  fi
}

@test "gate: generated-override walk also skips disabled modules" {
  _setup_sandbox
  mkdir -p "${SANDBOX_DIR}/src/agentic/aws/skills" "${SANDBOX_DIR}/storage/aws/skills"
  printf '%s\n' "---" "name: devbot:aws" "---" "" "# generated" \
    > "${SANDBOX_DIR}/storage/aws/skills/SKILL.md"
  : > "${SANDBOX_DIR}/storage/aws/skills/.devbot-generated"

  export _STUB_DISABLED='["aws"]'
  _run_flat

  if [[ -e "${SANDBOX_DIR}/.claude/skills/devbot:aws" ]]; then
    fail "disabled module's generated skill leaked into .claude/skills"
  fi
}

# ── Generated skill overrides (storage/<module>/skills) ─────────────────────
# Mirrors _link_skills: a module whose generated skill dir carries the
# `.devbot-generated` sentinel is flattened from there, so claudecode serves
# the same version-matched skill opencode does; without the sentinel the
# committed tree copy is flattened.

_setup_graphify_skills() {
  mkdir -p "${SANDBOX_DIR}/src/agentic/graphify/skills" "${SANDBOX_DIR}/storage/graphify/skills"
  printf '%s\n' "---" "name: devbot:graphify" "---" "" "# committed" \
    > "${SANDBOX_DIR}/src/agentic/graphify/skills/SKILL.md"
  printf '%s\n' "---" "name: devbot:graphify" "---" "" "# generated" \
    > "${SANDBOX_DIR}/storage/graphify/skills/SKILL.md"
}

@test "generated: a sentinel-marked storage skill overrides the committed tree copy" {
  _setup_sandbox
  _setup_graphify_skills
  : > "${SANDBOX_DIR}/storage/graphify/skills/.devbot-generated"

  _run_flat

  local link="${SANDBOX_DIR}/.claude/skills/devbot:graphify/SKILL.md"
  [ -L "${link}" ] || fail "graphify skill not flattened"
  [ "$(readlink "${link}")" = "${SANDBOX_DIR}/storage/graphify/skills/SKILL.md" ] \
    || fail "flatten did not prefer the sentinel-marked generated skill"
}

@test "generated: without the sentinel the committed tree copy is flattened" {
  _setup_sandbox
  _setup_graphify_skills

  _run_flat

  local link="${SANDBOX_DIR}/.claude/skills/devbot:graphify/SKILL.md"
  [ -L "${link}" ] || fail "graphify skill not flattened"
  [ "$(readlink "${link}")" = "${SANDBOX_DIR}/src/agentic/graphify/skills/SKILL.md" ] \
    || fail "committed skill must be flattened when no sentinel is present"
}
