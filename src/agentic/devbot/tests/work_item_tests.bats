#!/usr/bin/env bats
# =============================================================================
# src/agentic/devbot/tests/work_item_tests.bats
# The work-item lifecycle as one deterministic call per step: create writes a
# dated root with its backlog, promote moves it todo -> active, archive moves it
# active -> archive/YYYY/MM after gating its branches. The resolver is stubbed
# through PROJECT_FOR_PATH.
# =============================================================================

setup() {
    bats_load_library bats-support
    bats_load_library bats-assert

    TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
    MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
    TOOLS="$MODULE_DIR/tools"
    CREATE="$TOOLS/work-item-create.mcp.sh"
    PROMOTE="$TOOLS/work-item-promote.mcp.sh"

    command -v python3 >/dev/null || skip "python3 not installed"

    PROJECT="$BATS_TEST_TMPDIR/child"
    mkdir -p "$PROJECT/.agents/memory/work/todo" "$PROJECT/.agents/memory/work/active"

    RESOLVER="$BATS_TEST_TMPDIR/resolver.sh"
    cat >"$RESOLVER" <<STUB
#!/usr/bin/env bash
case "\$1" in
  "$PROJECT"|child|"child/"|.)
    cat <<JSON
{"name":"child-project","path":"$PROJECT","registered":true,"type":"\${WORKSPACE_TYPE:-repo}",
 "config":{"commit_memory":"true","workflow":"worktrees","devbot_dir":".agents"}}
JSON
    ;;
  *)
    echo "ERROR: path belongs to no registered project: \$1" >&2
    exit 3
    ;;
esac
STUB
    chmod +x "$RESOLVER"
    export PROJECT_FOR_PATH="$RESOLVER"
}

@test "mcp-meta describes the create tool" {
    run bash "$CREATE" mcp-meta
    assert_success
    assert_output --partial '"name":"work-item-create"'
}

@test "create writes a dated root with a backlog in work/todo" {
    run bash "$CREATE" --project "$PROJECT" --title "Add the thing" --brief "Why it matters."
    assert_success

    root=$(find "$PROJECT/.agents/memory/work/todo" -mindepth 1 -maxdepth 1 -type d | head -1)
    assert [ -n "$root" ]
    [[ "$(basename "$root")" =~ ^[0-9]{8}-[0-9]{6}-[0-9]{2}-add-the-thing$ ]]
    assert_output --partial "$root"
    assert [ -f "$root/backlog.md" ]
    run cat "$root/backlog.md"
    assert_output --partial "# Add the thing"
    assert_output --partial "**Status**: DRAFT"
    assert_output --partial "Why it matters."
}

@test "create reuses the root already holding the same slug" {
    run bash "$CREATE" --project "$PROJECT" --title "Add the thing"
    assert_success
    first="$output"

    run bash "$CREATE" --project "$PROJECT" --title "Add the thing"
    assert_success
    assert [ "$(find "$PROJECT/.agents/memory/work/todo" -mindepth 1 -maxdepth 1 -type d | wc -l)" -eq 1 ]
    [[ "$output" == *"$(printf '%s' "$first" | tail -1)"* ]]
}

@test "a polyrepo session without --project is refused" {
    WORKSPACE_TYPE=polyrepo run bash "$CREATE" --title "Add the thing"
    assert_equal "$status" 1
    assert_output --partial "--project"
}

@test "no --project in a plain repo resolves the current project" {
    run bash "$CREATE" --title "Add the thing"
    assert_success
}

@test "a missing --title is a usage error" {
    run bash "$CREATE" --project "$PROJECT"
    assert_equal "$status" 2
}

@test "promote moves a root from work/todo to work/active and prints its path" {
    mkdir -p "$PROJECT/.agents/memory/work/todo/20261213-124500-01-thing"
    run bash "$PROMOTE" --project "$PROJECT" --root 20261213-124500-01-thing
    assert_success
    assert_output --partial "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing"
    assert [ -d "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing" ]
    assert [ ! -e "$PROJECT/.agents/memory/work/todo/20261213-124500-01-thing" ]
}

@test "promote carries an epic's story folders with it" {
    mkdir -p "$PROJECT/.agents/memory/work/todo/20261213-124500-01-epic/20261213-125000-01-story"
    run bash "$PROMOTE" --project "$PROJECT" --root 20261213-124500-01-epic
    assert_success
    assert [ -d "$PROJECT/.agents/memory/work/active/20261213-124500-01-epic/20261213-125000-01-story" ]
}

@test "promoting a story nested inside an epic is refused, naming the epic root" {
    mkdir -p "$PROJECT/.agents/memory/work/todo/20261213-124500-01-epic/20261213-125000-01-story"
    run bash "$PROMOTE" --project "$PROJECT" \
        --root 20261213-124500-01-epic/20261213-125000-01-story
    assert_equal "$status" 1
    assert_output --partial "20261213-124500-01-epic"
    assert [ -d "$PROJECT/.agents/memory/work/todo/20261213-124500-01-epic" ]
    assert [ ! -e "$PROJECT/.agents/memory/work/active/20261213-124500-01-epic" ]
}

@test "an already-active root is reported and left alone" {
    mkdir -p "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing"
    run bash "$PROMOTE" --project "$PROJECT" --root 20261213-124500-01-thing
    assert_success
    assert_output --partial "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing"
}

@test "promoting a root that exists nowhere fails" {
    run bash "$PROMOTE" --project "$PROJECT" --root 20261213-124500-01-ghost
    assert_equal "$status" 1
}
