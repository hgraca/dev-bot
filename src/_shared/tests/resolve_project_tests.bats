#!/usr/bin/env bats
# =============================================================================
# src/_shared/tests/resolve_project_tests.bats
# _devbot_resolve_project_for_path maps a path to the registered devbot project
# that contains it (longest path-component prefix in the global config's
# `projects` array). Backs polyrepo memory-scoping and per-child config reads.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  PROJECT_ROOT="$(cd "$TEST_DIR/../../.." && pwd)"

  TMP="$(mktemp -d)"
  # Canonical (symlink-free) base — the helper matches on realpath.
  BASE="$(cd "$TMP" && pwd -P)"
  A="$BASE/a"
  AB="$BASE/ab"
  NESTED="$A/service"
  mkdir -p "$A" "$AB" "$NESTED"

  cat >"$BASE/global.jsonc" <<EOF
{
  // a comment the reader must strip
  "projects": ["$A", "$NESTED"]
}
EOF
}

teardown() {
  rm -rf "$TMP"
}

@test "resolves a child path to its registered project" {
  run bash -c "cd '$A' && touch child.txt"
  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/global.jsonc" bash -c \
    "source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_resolve_project_for_path '$A/child.txt'"
  assert_success
  assert_output "$A"
}

@test "longest registered prefix wins (nested project beats parent)" {
  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/global.jsonc" bash -c \
    "source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_resolve_project_for_path '$NESTED/x.py'"
  assert_success
  assert_output "$NESTED"
}

@test "no false match across a path-component boundary" {
  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/global.jsonc" bash -c \
    "source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_resolve_project_for_path '$AB'"
  assert_success
  assert_output ""
}

@test "prints the default when nothing contains the path" {
  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/global.jsonc" bash -c \
    "source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_resolve_project_for_path '$AB' '$AB'"
  assert_success
  assert_output "$AB"
}

@test "fails open to the default on a missing config" {
  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/missing.jsonc" bash -c \
    "source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_resolve_project_for_path '$A' '$A'"
  assert_success
  assert_output "$A"
}

@test "an unregistered project's own workspace settings win" {
  mkdir -p "$BASE/child"
  printf '{ "workspace": { "commit_memory": false, "workflow": "trunk" } }\n' >"$BASE/child/.devbot.project.jsonc"
  printf '{ "workspace": { "type": "repo", "commit_memory": true, "workflow": "worktrees" } }\n' >"$BASE/global.jsonc"

  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/global.jsonc" bash -c \
    "source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_get_workspace_config commit_memory '$BASE/child' && _devbot_get_workflow '$BASE/child'"
  assert_success
  assert_line --index 0 "false"
  assert_line --index 1 "trunk"
}

@test "a polyrepo session's child ignores its own config and reads the polyrepo's" {
  mkdir -p "$BASE/sup" "$BASE/child"
  printf '{ "workspace": { "type": "polyrepo", "commit_memory": true, "workflow": "worktrees" } }\n' >"$BASE/sup/.devbot.project.jsonc"
  printf '{ "workspace": { "commit_memory": false, "workflow": "trunk" } }\n' >"$BASE/child/.devbot.project.jsonc"
  printf '{ "projects": ["%s", "%s"] }\n' "$BASE/sup" "$BASE/child" >"$BASE/global.jsonc"

  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/global.jsonc" bash -c \
    "cd '$BASE/sup' && source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_get_workspace_config commit_memory '$BASE/child' && _devbot_get_workflow '$BASE/child'"
  assert_success
  assert_line --index 0 "true"
  assert_line --index 1 "worktrees"
}

@test "a session in the child keeps its own config" {
  mkdir -p "$BASE/sup" "$BASE/child"
  printf '{ "workspace": { "type": "polyrepo", "commit_memory": true, "workflow": "worktrees" } }\n' >"$BASE/sup/.devbot.project.jsonc"
  printf '{ "workspace": { "commit_memory": false, "workflow": "trunk" } }\n' >"$BASE/child/.devbot.project.jsonc"
  printf '{ "projects": ["%s", "%s"] }\n' "$BASE/sup" "$BASE/child" >"$BASE/global.jsonc"

  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/global.jsonc" bash -c \
    "cd '$BASE/child' && source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_get_workspace_config commit_memory '$BASE/child' && _devbot_get_workflow '$BASE/child'"
  assert_success
  assert_line --index 0 "false"
  assert_line --index 1 "trunk"
}

@test "the retired worktrees key is no longer read" {
  mkdir -p "$BASE/child"
  # A config that skipped init still carries the retired boolean; the reader
  # must not honour it — migration is the only path across.
  printf '{ "worktrees": false }\n' >"$BASE/child/.devbot.project.jsonc"
  printf '{ "workspace": { "workflow": "worktrees" } }\n' >"$BASE/global.jsonc"

  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/global.jsonc" bash -c \
    "source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_get_workflow '$BASE/child'"
  assert_success
  assert_output "worktrees"
}

@test "the effective workflow defaults to worktrees when nothing is set" {
  mkdir -p "$BASE/plain"

  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/missing.jsonc" bash -c \
    "source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_get_workflow '$BASE/plain'"
  assert_success
  assert_output "worktrees"
}

# ── _devbot_resolve_project_dir — a path flag that takes dir OR name ─────────

@test "_devbot_resolve_project_dir: resolves an existing directory to its path" {
  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/global.jsonc" bash -c \
    "source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_resolve_project_dir '$A'"
  assert_success
  assert_output "$A"
}

@test "_devbot_resolve_project_dir: resolves a registered project name" {
  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/global.jsonc" bash -c \
    "source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_resolve_project_dir a"
  assert_success
  assert_output "$A"
}

@test "_devbot_resolve_project_dir: an unknown name fails loudly" {
  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/global.jsonc" bash -c \
    "source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_resolve_project_dir nosuchproject"
  assert_failure 3
  assert_output --partial "no registered project name"
}

@test "_devbot_resolve_project_dir: a missing path is not name-matched" {
  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/global.jsonc" bash -c \
    "source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_resolve_project_dir '/nonexistent/a'"
  assert_failure 3
  assert_output --partial "no such project directory"
}

@test "_devbot_resolve_project_dir: an ambiguous name lists the candidates" {
  local twin="$BASE/nested2/a"
  mkdir -p "$twin"
  printf '{ "projects": ["%s", "%s"] }\n' "$A" "$twin" >"$BASE/global.jsonc"

  run env -u DEV_BOT_ROOT DEV_BOT_GLOBAL_CONFIG="$BASE/global.jsonc" bash -c \
    "source '$PROJECT_ROOT/src/_shared/functions.sh' && _devbot_resolve_project_dir a"
  assert_failure 4
  assert_output --partial "ambiguous project name 'a'"
  assert_output --partial "$twin"
}
