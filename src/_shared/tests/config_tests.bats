#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/config_tests.bats
# Tests for _devbot_get_config — the canonical config getter with
# project-first, global-fallback precedence — and its wrappers
# _devbot_get_project_dir / _devbot_get_harness.
#
# Run from project root:
#   bats src/_shared/tests/config_tests.bats
#
# Regression: commit_memory was previously read from .devbot.project.jsonc
# only; a value set in .devbot.global.jsonc was ignored. _devbot_get_config
# merges the global config as a fallback (explicit project value wins).
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  PROJECT_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../../.." && pwd)"
  SANDBOX_DIR="$(mktemp -d)"

  command -v python3 &>/dev/null || skip "python3 not installed"

  # The sandbox plays the devbot root: it holds the fixture global config plus
  # the real read_jsonc.py reader (both resolved via DEV_BOT_ROOT).
  mkdir -p "${SANDBOX_DIR}/src/_shared"
  cp "${PROJECT_ROOT}/src/_shared/read_jsonc.py" "${SANDBOX_DIR}/src/_shared/read_jsonc.py"

  export DEV_BOT_ROOT="${SANDBOX_DIR}"
  # shellcheck source=../functions.sh
  source "${PROJECT_ROOT}/src/_shared/functions.sh"

  # Per-test project dir with its own .devbot.project.jsonc
  PROJECT_DIR="$(mktemp -d)"
}

teardown() {
  rm -rf "${SANDBOX_DIR}" "${PROJECT_DIR}" 2>/dev/null || true
}

# ── Fixture helpers ──────────────────────────────────────────────────────────

# Write a global config into the sandbox (JSON body passed as $1).
_write_global_cfg() {
  printf '%s\n' "$1" > "${SANDBOX_DIR}/.devbot.global.jsonc"
}

# Write a project config into PROJECT_DIR (JSON body passed as $1).
_write_project_cfg() {
  printf '%s\n' "$1" > "${PROJECT_DIR}/.devbot.project.jsonc"
}

# ── _devbot_get_workspace_config ──────────────────────────────────────────────────────

@test "_devbot_get_workspace_config falls back to global when project key is absent (commit_memory bug)" {
  _write_global_cfg '{ "workspace": { "commit_memory": true } }'
  # project config exists but does not declare the key (template-like)
  _write_project_cfg '{ "project_name": "demo" }'

  run _devbot_get_workspace_config "commit_memory" "${PROJECT_DIR}"
  assert_success
  assert_output "true"
}

@test "_devbot_get_workspace_config falls back to global when project config file is missing" {
  _write_global_cfg '{ "workspace": { "commit_memory": true } }'

  run _devbot_get_workspace_config "commit_memory" "${PROJECT_DIR}"
  assert_success
  assert_output "true"
}

@test "_devbot_get_workspace_config lets an explicit project false win over global true" {
  _write_global_cfg '{ "workspace": { "commit_memory": true } }'
  _write_project_cfg '{ "workspace": { "commit_memory": false } }'

  run _devbot_get_workspace_config "commit_memory" "${PROJECT_DIR}"
  assert_success
  assert_output "false"
}

@test "_devbot_get_workspace_config lets an explicit project true win over global false" {
  _write_global_cfg '{ "workspace": { "commit_memory": false } }'
  _write_project_cfg '{ "workspace": { "commit_memory": true } }'

  run _devbot_get_workspace_config "commit_memory" "${PROJECT_DIR}"
  assert_success
  assert_output "true"
}

@test "_devbot_get_workspace_config returns project value when global config is absent" {
  _write_project_cfg '{ "workspace": { "commit_memory": true } }'

  run _devbot_get_workspace_config "commit_memory" "${PROJECT_DIR}"
  assert_success
  assert_output "true"
}

@test "_devbot_get_workspace_config returns empty when key is unset in both configs" {
  run _devbot_get_workspace_config "commit_memory" "${PROJECT_DIR}"
  assert_success
  assert_output ""
}

# ── _devbot_get_project_dir (wrapper) ───────────────────────────────────────

@test "_devbot_get_project_dir defaults to .agents when unset everywhere" {
  run _devbot_get_project_dir "${PROJECT_DIR}"
  assert_success
  assert_output ".agents"
}

@test "_devbot_get_project_dir lets project value win over global" {
  _write_project_cfg '{ "devbot_dir": ".dev" }'
  _write_global_cfg '{ "devbot_dir": ".glob" }'

  run _devbot_get_project_dir "${PROJECT_DIR}"
  assert_success
  assert_output ".dev"
}

@test "_devbot_get_project_dir falls back to global value" {
  _write_global_cfg '{ "devbot_dir": ".glob" }'

  run _devbot_get_project_dir "${PROJECT_DIR}"
  assert_success
  assert_output ".glob"
}

# ── _devbot_get_harness (wrapper) ───────────────────────────────────────────

@test "_devbot_get_harness passes through a valid value" {
  _write_project_cfg '{ "harness": "claudecode" }'

  run _devbot_get_harness "${PROJECT_DIR}"
  assert_success
  assert_output "claudecode"
}

@test "_devbot_get_harness defaults to opencode for an invalid value" {
  _write_project_cfg '{ "harness": "bogus" }'

  run _devbot_get_harness "${PROJECT_DIR}"
  assert_success
  assert_output "opencode"
}

@test "_devbot_get_harness falls back to global value" {
  _write_project_cfg '{ "project_name": "demo" }'
  _write_global_cfg '{ "harness": "claudecode" }'

  run _devbot_get_harness "${PROJECT_DIR}"
  assert_success
  assert_output "claudecode"
}

# ── _devbot_get_disabled_modules (harness enablement) ───────────────────────
# Harness enablement is the root `harness` key alone: exactly one harness is
# enabled, and a harness name in the modules maps is ignored.

@test "_devbot_get_disabled_modules enables only the selected harness" {
  _write_project_cfg '{ "harness": "opencode" }'

  run _devbot_get_disabled_modules "${PROJECT_DIR}"
  assert_success
  refute_output --partial '"opencode"'
  assert_output --partial '"claudecode"'
}

@test "_devbot_get_disabled_modules ignores an explicit false on the selected harness" {
  _write_project_cfg '{ "harness": "opencode", "modules": { "opencode": false } }'

  run _devbot_get_disabled_modules "${PROJECT_DIR}"
  assert_success
  refute_output --partial '"opencode"'
}

@test "_devbot_get_disabled_modules ignores an explicit true on an unselected harness" {
  _write_project_cfg '{ "harness": "opencode", "modules": { "claudecode": true } }'

  run _devbot_get_disabled_modules "${PROJECT_DIR}"
  assert_success
  assert_output --partial '"claudecode"'
}

@test "_devbot_get_disabled_modules selects the harness from the global config" {
  _write_project_cfg '{ "project_name": "demo" }'
  _write_global_cfg '{ "harness": "claudecode" }'

  run _devbot_get_disabled_modules "${PROJECT_DIR}"
  assert_success
  refute_output --partial '"claudecode"'
  assert_output --partial '"opencode"'
}

@test "_devbot_get_disabled_modules ignores a harness entry in the global map" {
  # The shipped configs carry "claudecode": false in the GLOBAL modules map, so
  # that is the branch that matters in production.
  _write_global_cfg '{ "harness": "opencode", "modules": { "opencode": false } }'

  run _devbot_get_disabled_modules "${PROJECT_DIR}"
  assert_success
  refute_output --partial '"opencode"'
}

@test "_devbot_get_disabled_modules output is exactly the engine pair plus every other harness" {
  _write_project_cfg '{ "harness": "claudecode", "modules": { "react": false } }'

  run _devbot_get_disabled_modules "${PROJECT_DIR}"
  assert_success
  assert_output '["mdctx", "opencode", "opencode-v2", "opencodebase-index", "qmd", "react"]'
}

@test "_devbot_get_disabled_modules disables the unselected harness without src/harnesses" {
  # A partial install (or a sandbox holding only src/_shared) must not fall back
  # to enabling both harnesses.
  local bare
  bare="$(mktemp -d)"
  mkdir -p "${bare}/src/_shared"
  # The config getters delegate to resolve_project.py --setting (one
  # implementation of project → global → default), and the module gate to
  # module_gate.py, so both are part of the minimal shared set this sandbox
  # needs alongside read_jsonc.py.
  cp "${PROJECT_ROOT}/src/_shared/functions.sh" "${PROJECT_ROOT}/src/_shared/read_jsonc.py" \
    "${PROJECT_ROOT}/src/_shared/resolve_project.py" "${PROJECT_ROOT}/src/_shared/module_gate.py" \
    "${bare}/src/_shared/"
  printf '%s\n' '{ "harness": "claudecode" }' > "${bare}/.devbot.global.jsonc"

  run env DEV_BOT_ROOT="${bare}" bash -c \
    'source "$1/src/_shared/functions.sh"; _devbot_get_disabled_modules "$2"' _ "${bare}" "${PROJECT_DIR}"

  assert_success
  assert_output --partial '"opencode"'
  refute_output --partial '"claudecode"'

  rm -rf "${bare}"
}

@test "_devbot_get_disabled_modules reads the harness from the cwd when given no project" {
  # `devbot list` calls it without a path. The module maps stay global-only, but
  # the harness follows the caller's directory — the behaviour the old
  # `_devbot_get_harness ""` had, because an empty path defaulted to $(pwd).
  _write_project_cfg '{ "harness": "claudecode" }'
  _write_global_cfg '{ "harness": "opencode" }'

  run bash -c '
    cd "${1}" || exit 1
    export DEV_BOT_ROOT="${2}"
    source "${3}"
    _devbot_get_disabled_modules
  ' _ "${PROJECT_DIR}" "${DEV_BOT_ROOT}" "${PROJECT_ROOT}/src/_shared/functions.sh"
  assert_success
  refute_output --partial '"claudecode"'
  assert_output --partial '"opencode"'
}
