#!/usr/bin/env bats
# =============================================================================
# src/tools/external-modules/tests/aliases_and_casing_tests.bats
# Two helpers a module declaration depends on:
#
#   - _external_module_alias_paths: several entries can share one clone (the
#     amplitude module declares two builder-skills groups), and a single sparse
#     checkout has to materialize every one of them or the later entry's tree
#     never lands on a fresh init.
#   - _external_module_normalize_skill_filenames: upstream repos ship SKILL.MD as
#     well as SKILL.md, and both harnesses match the literal lowercase name, so
#     an unnormalized file is an invisible skill. It touches a MANAGED checkout
#     only, and only inside a validated path.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")" && pwd)"
  MODULE_DIR="$(cd "${TEST_DIR}/.." && pwd)"

  SANDBOX="$(mktemp -d)"
  export DEV_BOT_ROOT="${SANDBOX}"
  # shellcheck source=../functions.sh
  source "${MODULE_DIR}/functions.sh"
}

teardown() {
  rm -rf "${SANDBOX}" 2>/dev/null || true
}

# One `name\x1furl\x1flocal_path\x1fpaths_json` line, the shape both callers parse.
_entry_line() {
  printf '%s\x1f%s\x1f%s\x1f%s\n' "$1" "$2" "$3" "$4"
}

# A managed checkout, the only kind the normalizer may rewrite.
_new_clone() {
  local dir="${SANDBOX}/vendor/acme/repo"
  mkdir -p "${dir}/.git"
  printf '%s' "${dir}"
}

# ── alias paths ──────────────────────────────────────────────────────────────

@test "alias paths: the other entry sharing the clone contributes its paths" {
  local url="https://github.com/amplitude/builder-skills.git"
  local entries
  entries="$(_entry_line amp-analytics "${url}" "" '{"skills":"analytics-skills/skills"}')"$'\n'
  entries+="$(_entry_line amp-engineering "${url}" "" '{"skills":"engineering-skills/skills"}')"

  run _external_module_alias_paths amp-analytics "${url}" '{"skills":"analytics-skills/skills"}' "${entries}"

  assert_success
  assert_output '{"skills":"engineering-skills/skills"}'
}

@test "alias paths: a different repository, a local path and itself are excluded" {
  local url="https://github.com/amplitude/builder-skills.git"
  local other="https://github.com/someone/else.git"
  local entries
  entries="$(_entry_line amp-analytics "${url}" "" '{"skills":"analytics-skills/skills"}')"$'\n'
  entries+="$(_entry_line other-repo "${other}" "" '{"skills":"skills"}')"$'\n'
  entries+="$(_entry_line local-mod "${url}" "/tmp/local" '{"skills":"local-skills"}')"

  run _external_module_alias_paths amp-analytics "${url}" '{"skills":"analytics-skills/skills"}' "${entries}"

  assert_success
  assert_output ""
}

# ── skill filename casing ────────────────────────────────────────────────────

@test "normalize: an uppercase SKILL.MD becomes SKILL.md inside the skills path" {
  local repo
  repo="$(_new_clone)"
  mkdir -p "${repo}/analytics-skills/skills/monitor-experiments" \
    "${repo}/analytics-skills/skills/create-chart" \
    "${repo}/other"
  : >"${repo}/analytics-skills/skills/monitor-experiments/SKILL.MD"
  : >"${repo}/analytics-skills/skills/create-chart/SKILL.md"
  : >"${repo}/other/SKILL.MD"

  _external_module_normalize_skill_filenames "${repo}" '{"skills":"analytics-skills/skills"}'

  [ -f "${repo}/analytics-skills/skills/monitor-experiments/SKILL.md" ]
  # `ls` prints the stored name, so this also holds on a case-insensitive fs.
  local names
  names="$(ls "${repo}/analytics-skills/skills/monitor-experiments")"
  [[ "${names}" != *"SKILL.MD"* ]] || fail "uppercase SKILL.MD survived"
  # An already-correct file is left alone.
  [ -f "${repo}/analytics-skills/skills/create-chart/SKILL.md" ]
  # Outside the declared skills path nothing is touched.
  names="$(ls "${repo}/other")"
  [[ "${names}" == *"SKILL.MD"* ]] || fail "normalized a file outside the declared path"
}

@test "normalize: a declaration without a skills path is a no-op" {
  local repo
  repo="$(_new_clone)"
  mkdir -p "${repo}/agents"
  : >"${repo}/agents/SKILL.MD"

  _external_module_normalize_skill_filenames "${repo}" '{"agents":"agents"}'

  [ -f "${repo}/agents/SKILL.MD" ]
}

@test "normalize: a path that escapes its base is refused before any find" {
  # A `skills` value of "../outside" would otherwise reach find/mv and rename a
  # file outside the checkout.
  local repo
  repo="$(_new_clone)"
  mkdir -p "${SANDBOX}/vendor/acme/outside"
  : >"${SANDBOX}/vendor/acme/outside/SKILL.MD"

  _external_module_normalize_skill_filenames "${repo}" '{"skills":"../outside"}'

  local names
  names="$(ls "${SANDBOX}/vendor/acme/outside")"
  [[ "${names}" == *"SKILL.MD"* ]] || fail "renamed a file outside the checkout"
}

@test "normalize: a local_path module's own tree is never rewritten" {
  # local_path is the documented customization path: init must not leave the
  # user's repository dirty.
  local local_src="${SANDBOX}/user/repo"
  mkdir -p "${local_src}/.git" "${local_src}/skills/upper"
  : >"${local_src}/skills/upper/SKILL.MD"

  _external_module_normalize_skill_filenames "${local_src}" '{"skills":"skills"}'

  local names
  names="$(ls "${local_src}/skills/upper")"
  [[ "${names}" == *"SKILL.MD"* ]] || fail "rewrote a local_path source"
}
