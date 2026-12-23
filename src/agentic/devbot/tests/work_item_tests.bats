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
    ARCHIVE="$TOOLS/work-item-archive.mcp.sh"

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
 "config":{"commit_memory":"true","workflow":"worktrees","devbot_dir":"\${DEV_BOT_DIR:-.agents}"}}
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
    assert_output --partial "sits inside the epic root 20261213-124500-01-epic"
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

# --- archive -----------------------------------------------------------------

# A git project with an origin, so the branch gate has refs to read.
seed_repo() {
    git -C "$PROJECT" init -q -b main
    git -C "$PROJECT" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
    git init -q --bare "$BATS_TEST_TMPDIR/origin.git"
    git -C "$PROJECT" remote add origin "$BATS_TEST_TMPDIR/origin.git"
    git -C "$PROJECT" push -q origin main
    git -C "$PROJECT" fetch -q origin
    # a fake gh answering the PR query from $GH_PRS, recording how it was called
    mkdir -p "$BATS_TEST_TMPDIR/bin"
    GH_CALLS="$BATS_TEST_TMPDIR/gh-calls"
    export GH_CALLS
    cat >"$BATS_TEST_TMPDIR/bin/gh" <<'GH'
#!/usr/bin/env bash
printf '%s|%s\n' "$(pwd -P)" "$*" >"$GH_CALLS"
printf '%s\n' "${GH_PRS:-[]}"
GH
    chmod +x "$BATS_TEST_TMPDIR/bin/gh"
    export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

@test "mcp-meta describes the promote and archive tools" {
    run bash "$PROMOTE" mcp-meta
    assert_success
    assert_output --partial '"name":"work-item-promote"'
    run bash "$ARCHIVE" mcp-meta
    assert_success
    assert_output --partial '"name":"work-item-archive"'
    assert_output --partial '"timeoutMs":1800000'
}

@test "a remote branch advanced past the merged head refuses the archive" {
    seed_repo
    seed_active
    git -C "$PROJECT" checkout -q -b feat/thing
    git -C "$PROJECT" -c user.email=t@t -c user.name=t commit -q --allow-empty -m merged
    merged_head="$(git -C "$PROJECT" rev-parse feat/thing)"
    git -C "$PROJECT" push -q origin feat/thing
    git -C "$PROJECT" -c user.email=t@t -c user.name=t commit -q --allow-empty -m later
    git -C "$PROJECT" push -q origin feat/thing
    git -C "$PROJECT" fetch -q origin
    git -C "$PROJECT" checkout -q main
    git -C "$PROJECT" branch -f feat/thing "$merged_head"
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$merged_head"'","mergedAt":"2026-12-23T10:00:00Z"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_equal "$status" 1
    assert_output --partial "does not match the merged head"
    git -C "$PROJECT" rev-parse --verify -q refs/heads/feat/thing >/dev/null
}

@test "promote refuses a dot root and moves nothing" {
    mkdir -p "$PROJECT/.agents/memory/work/todo/20261213-124500-01-thing"
    for root in . ..; do
        run bash "$PROMOTE" --project "$PROJECT" --root "$root"
        assert_equal "$status" 1
        assert [ -d "$PROJECT/.agents/memory/work/todo/20261213-124500-01-thing" ]
        assert [ ! -e "$PROJECT/.agents/memory/work/active/todo" ]
    done
}

@test "archive refuses a dot root and leaves active/ alone" {
    seed_active
    run bash "$ARCHIVE" --project "$PROJECT" --root . --outcome done
    assert_equal "$status" 1
    assert [ -d "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing" ]
}

@test "a promote onto an existing active root is refused instead of nested" {
    mkdir -p "$PROJECT/.agents/memory/work/todo/20261213-124500-01-thing"
    mkdir -p "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing"
    run bash "$PROMOTE" --project "$PROJECT" --root 20261213-124500-01-thing
    assert_equal "$status" 1
    assert [ ! -e "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing/20261213-124500-01-thing" ]
}

@test "an invalid --slug is a usage error, never a path" {
    run bash "$CREATE" --project "$PROJECT" --title "x" --slug "../../escaped-slug"
    assert_equal "$status" 2
    assert [ ! -e "$PROJECT/.agents/escaped-slug" ]
}

seed_active() {
    mkdir -p "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing"
    printf '# thing\n\n**Status**: FINAL\n' \
        >"$PROJECT/.agents/memory/work/active/20261213-124500-01-thing/backlog.md"
}

@test "archive moves an active root to archive/YYYY/MM and records the outcome" {
    seed_active
    run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing --outcome done
    assert_success
    dest="$PROJECT/.agents/memory/work/archive/$(date -u +%Y/%m)/20261213-124500-01-thing"
    assert [ -d "$dest" ]
    assert [ ! -e "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing" ]
    assert_output --partial "$dest"
    run cat "$dest/backlog.md"
    assert_output --partial "**Delivery**: done"
}

@test "archive leaves a Delivery line the session already wrote" {
    seed_active
    printf '# thing\n\n**Status**: DRAFT\n**Delivery**: merged full detail\n' \
        >"$PROJECT/.agents/memory/work/active/20261213-124500-01-thing/backlog.md"
    run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing --outcome done
    assert_success
    run cat "$PROJECT/.agents/memory/work/archive/$(date -u +%Y/%m)/20261213-124500-01-thing/backlog.md"
    assert_output --partial "**Delivery**: merged full detail"
    refute_output --partial "**Delivery**: done"
}

@test "archiving a root still in work/todo is refused" {
    mkdir -p "$PROJECT/.agents/memory/work/todo/20261213-124500-01-thing"
    run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing --outcome done
    assert_equal "$status" 1
    assert [ -d "$PROJECT/.agents/memory/work/todo/20261213-124500-01-thing" ]
}

@test "a missing --outcome is a usage error" {
    seed_active
    run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing
    assert_equal "$status" 2
}

@test "a branch whose pull request is still open refuses the archive" {
    seed_repo
    seed_active
    git -C "$PROJECT" branch feat/thing
    GH_PRS='[{"number":7,"state":"OPEN","headRefOid":"'"$(git -C "$PROJECT" rev-parse feat/thing)"'"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_equal "$status" 1
    assert_output --partial "feat/thing"
    assert [ -d "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing" ]
    git -C "$PROJECT" rev-parse --verify -q feat/thing >/dev/null
}

@test "a merged branch has its worktree and local branch removed, then the root archives" {
    seed_repo
    seed_active
    git -C "$PROJECT" branch feat/thing
    wt="$BATS_TEST_TMPDIR/wt-thing"
    git -C "$PROJECT" worktree add -q "$wt" feat/thing
    head="$(git -C "$PROJECT" rev-parse feat/thing)"
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$head"'","mergedAt":"2026-12-23T10:00:00Z"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_success
    assert [ ! -d "$wt" ]
    run git -C "$PROJECT" rev-parse --verify -q refs/heads/feat/thing
    assert_failure
    assert [ -d "$PROJECT/.agents/memory/work/archive/$(date -u +%Y/%m)/20261213-124500-01-thing" ]
    # the PR query is scoped to the branch and the base, run in the owning repo
    run cat "$GH_CALLS"
    assert_output --partial "$(cd "$PROJECT" && pwd -P)|pr list --head feat/thing --base main"
    assert_output --partial "--state all"
}

@test "a symlinked todo directory is refused" {
    rmdir "$PROJECT/.agents/memory/work/todo"
    mkdir -p "$BATS_TEST_TMPDIR/outside"
    ln -s "$BATS_TEST_TMPDIR/outside" "$PROJECT/.agents/memory/work/todo"
    run bash "$CREATE" --project "$PROJECT" --title "Add the thing"
    assert_equal "$status" 1
    assert_output --partial "symlink"
    assert [ -z "$(ls -A "$BATS_TEST_TMPDIR/outside")" ]
}

@test "a symlinked archive destination is refused" {
    seed_active
    mkdir -p "$PROJECT/.agents/memory/work/archive" "$BATS_TEST_TMPDIR/outside"
    ln -s "$BATS_TEST_TMPDIR/outside" "$PROJECT/.agents/memory/work/archive/$(date -u +%Y)"
    run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing --outcome done
    assert_equal "$status" 1
    assert_output --partial "symlink"
    assert [ -d "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing" ]
}

@test "the default branch itself is refused as a --branch, even detached" {
    seed_repo
    seed_active
    head="$(git -C "$PROJECT" rev-parse main)"
    git -C "$PROJECT" checkout -q --detach
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$head"'","mergedAt":"2026-12-23T10:00:00Z"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch main
    assert_equal "$status" 1
    assert_output --partial "default branch"
    git -C "$PROJECT" rev-parse --verify -q refs/heads/main >/dev/null
    assert [ -d "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing" ]
}

@test "a symlinked candidate root is refused by the reuse scan" {
    mkdir -p "$BATS_TEST_TMPDIR/outside"
    ln -s "$BATS_TEST_TMPDIR/outside" \
        "$PROJECT/.agents/memory/work/todo/20261213-124500-01-add-the-thing"
    run bash "$CREATE" --project "$PROJECT" --title "Add the thing"
    assert_equal "$status" 1
    assert_output --partial "symlink"
}

@test "a closed, unmerged pull request refuses the archive" {
    seed_repo
    seed_active
    git -C "$PROJECT" branch feat/thing
    head="$(git -C "$PROJECT" rev-parse feat/thing)"
    GH_PRS='[{"number":7,"state":"CLOSED","headRefOid":"'"$head"'","mergedAt":null}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_equal "$status" 1
    assert_output --partial "closed pull request that was not merged"
    git -C "$PROJECT" rev-parse --verify -q refs/heads/feat/thing >/dev/null
}

@test "an unwritable archive destination refuses before any branch is dropped" {
    seed_repo
    seed_active
    mkdir -p "$PROJECT/.agents/memory/work/archive"
    chmod 555 "$PROJECT/.agents/memory/work/archive"
    git -C "$PROJECT" branch feat/thing
    head="$(git -C "$PROJECT" rev-parse feat/thing)"
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$head"'","mergedAt":"2026-12-23T10:00:00Z"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    chmod 755 "$PROJECT/.agents/memory/work/archive"
    assert_equal "$status" 1
    assert_output --partial "refusing to archive"
    git -C "$PROJECT" rev-parse --verify -q refs/heads/feat/thing >/dev/null
}

@test "a merged and a later closed pull request refuse the archive" {
    seed_repo
    seed_active
    git -C "$PROJECT" branch feat/thing
    head="$(git -C "$PROJECT" rev-parse feat/thing)"
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$head"'","mergedAt":"2026-12-23T09:00:00Z"},{"number":8,"state":"CLOSED","headRefOid":"'"$head"'","mergedAt":null}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_equal "$status" 1
    assert_output --partial "closed pull request that was not merged"
    git -C "$PROJECT" rev-parse --verify -q refs/heads/feat/thing >/dev/null
}

@test "two concurrent creates for one title make a single root" {
    bash "$CREATE" --project "$PROJECT" --title "Add the thing" >"$BATS_TEST_TMPDIR/first" &
    bash "$CREATE" --project "$PROJECT" --title "Add the thing" >"$BATS_TEST_TMPDIR/second" &
    wait
    assert [ "$(find "$PROJECT/.agents/memory/work/todo" -mindepth 1 -maxdepth 1 -type d | wc -l)" -eq 1 ]
    cmp -s "$BATS_TEST_TMPDIR/first" "$BATS_TEST_TMPDIR/second"
}

@test "an unwritable active directory refuses before any branch is dropped" {
    seed_repo
    seed_active
    chmod 555 "$PROJECT/.agents/memory/work/active"
    git -C "$PROJECT" branch feat/thing
    head="$(git -C "$PROJECT" rev-parse feat/thing)"
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$head"'","mergedAt":"2026-12-23T10:00:00Z"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    chmod 755 "$PROJECT/.agents/memory/work/active"
    assert_equal "$status" 1
    assert_output --partial "not writable"
    git -C "$PROJECT" rev-parse --verify -q refs/heads/feat/thing >/dev/null
}

@test "a symlinked backlog is refused" {
    seed_active
    outside="$BATS_TEST_TMPDIR/outside.md"
    printf '# outside\n' >"$outside"
    backlog="$PROJECT/.agents/memory/work/active/20261213-124500-01-thing/backlog.md"
    rm "$backlog"
    ln -s "$outside" "$backlog"
    run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing --outcome done
    assert_equal "$status" 1
    assert_output --partial "symlink"
    assert [ -d "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing" ]
}

@test "a devbot_dir that escapes the project is refused" {
    DEV_BOT_DIR=../escape run bash "$CREATE" --project "$PROJECT" --title "Add the thing"
    assert_equal "$status" 1
    assert_output --partial "escapes the project"
    assert [ ! -e "$BATS_TEST_TMPDIR/escape" ]
}

@test "a failed origin fetch refuses the archive before any branch is dropped" {
    seed_repo
    seed_active
    git -C "$PROJECT" branch feat/thing
    head="$(git -C "$PROJECT" rev-parse feat/thing)"
    git -C "$PROJECT" remote set-url origin "$BATS_TEST_TMPDIR/gone.git"
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$head"'","mergedAt":"2026-12-23T10:00:00Z"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_equal "$status" 1
    assert_output --partial "fetch --prune origin failed"
    git -C "$PROJECT" rev-parse --verify -q refs/heads/feat/thing >/dev/null
}

@test "an existing archive destination refuses before any branch is dropped" {
    seed_repo
    seed_active
    mkdir -p "$PROJECT/.agents/memory/work/archive/$(date -u +%Y/%m)/20261213-124500-01-thing"
    git -C "$PROJECT" branch feat/thing
    head="$(git -C "$PROJECT" rev-parse feat/thing)"
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$head"'","mergedAt":"2026-12-23T10:00:00Z"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_equal "$status" 1
    assert_output --partial "already exists"
    git -C "$PROJECT" rev-parse --verify -q refs/heads/feat/thing >/dev/null
    assert [ -d "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing" ]
}

@test "a branch with no pull request that is not merged into the default is refused" {
    seed_repo
    seed_active
    git -C "$PROJECT" checkout -q -b feat/thing
    git -C "$PROJECT" -c user.email=t@t -c user.name=t commit -q --allow-empty -m work
    git -C "$PROJECT" push -q origin feat/thing
    git -C "$PROJECT" fetch -q origin
    git -C "$PROJECT" checkout -q main
    GH_PRS='[]' run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_equal "$status" 1
    assert_output --partial "not merged"
    assert [ -d "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing" ]
    git -C "$PROJECT" rev-parse --verify -q refs/heads/feat/thing >/dev/null
}

@test "a merged branch holding commits past its merged head is refused" {
    seed_repo
    seed_active
    merged_head="$(git -C "$PROJECT" rev-parse main)"
    git -C "$PROJECT" checkout -q -b feat/thing
    git -C "$PROJECT" -c user.email=t@t -c user.name=t commit -q --allow-empty -m untracked
    git -C "$PROJECT" checkout -q main
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$merged_head"'","mergedAt":"2026-12-23T10:00:00Z"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_equal "$status" 1
    assert_output --partial "past its merged head"
}

@test "a branch with a dirty worktree is refused" {
    seed_repo
    seed_active
    git -C "$PROJECT" branch feat/thing
    wt="$BATS_TEST_TMPDIR/wt-dirty"
    git -C "$PROJECT" worktree add -q "$wt" feat/thing
    printf 'scratch\n' >"$wt/notes.txt"
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$(git -C "$PROJECT" rev-parse feat/thing)"'"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_equal "$status" 1
    assert_output --partial "uncommitted"
    assert [ -d "$wt" ]
}

@test "a merged branch whose local ref is already gone archives cleanly" {
    seed_repo
    seed_active
    git -C "$PROJECT" branch feat/thing
    head="$(git -C "$PROJECT" rev-parse feat/thing)"
    git -C "$PROJECT" branch -D feat/thing >/dev/null
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$head"'","mergedAt":"2026-12-23T10:00:00Z"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_success
    assert [ -d "$PROJECT/.agents/memory/work/archive/$(date -u +%Y/%m)/20261213-124500-01-thing" ]
}

@test "create reuses a legacy root with the same slug and no counter" {
    mkdir -p "$PROJECT/.agents/memory/work/todo/20261125-195500-add-the-thing"
    run bash "$CREATE" --project "$PROJECT" --title "Add the thing"
    assert_success
    assert_output --partial "20261125-195500-add-the-thing"
    assert [ "$(find "$PROJECT/.agents/memory/work/todo" -mindepth 1 -maxdepth 1 -type d | wc -l)" -eq 1 ]
}

@test "a branch with no pull request is refused when origin holds a different tip" {
    seed_repo
    seed_active
    git -C "$PROJECT" checkout -q -b feat/thing
    git -C "$PROJECT" -c user.email=t@t -c user.name=t commit -q --allow-empty -m work
    git -C "$PROJECT" push -q origin feat/thing
    git -C "$PROJECT" fetch -q origin
    git -C "$PROJECT" reset -q --hard HEAD~1
    git -C "$PROJECT" checkout -q main
    GH_PRS='[]' run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_equal "$status" 1
    assert_output --partial "differ"
    git -C "$PROJECT" rev-parse --verify -q refs/heads/feat/thing >/dev/null
}

@test "a branch checked out in the main checkout is refused" {
    seed_repo
    seed_active
    git -C "$PROJECT" checkout -q -b feat/thing
    head="$(git -C "$PROJECT" rev-parse feat/thing)"
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$head"'","mergedAt":"2026-12-23T10:00:00Z"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_equal "$status" 1
    assert_output --partial "checked out in the main checkout"
    git -C "$PROJECT" rev-parse --verify -q refs/heads/feat/thing >/dev/null
}

@test "an unwritable record refuses before any branch is dropped" {
    seed_repo
    seed_active
    backlog="$PROJECT/.agents/memory/work/active/20261213-124500-01-thing/backlog.md"
    chmod 444 "$backlog"
    git -C "$PROJECT" branch feat/thing
    head="$(git -C "$PROJECT" rev-parse feat/thing)"
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$head"'","mergedAt":"2026-12-23T10:00:00Z"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    chmod 644 "$backlog"
    assert_equal "$status" 1
    assert_output --partial "not writable"
    git -C "$PROJECT" rev-parse --verify -q refs/heads/feat/thing >/dev/null
}

@test "the remote's own default branch is resolved, not only main or master" {
    seed_repo
    seed_active
    git -C "$PROJECT" push -q origin main:develop
    git --git-dir="$BATS_TEST_TMPDIR/origin.git" symbolic-ref HEAD refs/heads/develop
    git -C "$PROJECT" fetch -q origin
    git -C "$PROJECT" branch feat/thing
    head="$(git -C "$PROJECT" rev-parse feat/thing)"
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$head"'","mergedAt":"2026-12-23T10:00:00Z"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_success
    run cat "$GH_CALLS"
    assert_output --partial "--base develop"
}

@test "archiving a story nested inside an epic is refused, naming the epic root" {
    mkdir -p "$PROJECT/.agents/memory/work/active/20261213-124500-01-epic/20261213-125000-01-story"
    run bash "$ARCHIVE" --project "$PROJECT" \
        --root 20261213-124500-01-epic/20261213-125000-01-story --outcome done
    assert_equal "$status" 1
    assert_output --partial "sits inside the epic root 20261213-124500-01-epic"
    assert [ -d "$PROJECT/.agents/memory/work/active/20261213-124500-01-epic" ]
}

@test "a symlinked path to a root is refused" {
    seed_active
    ln -s "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing" \
        "$PROJECT/.agents/memory/work/active/link-root"
    run bash "$ARCHIVE" --project "$PROJECT" \
        --root "$PROJECT/.agents/memory/work/active/link-root" --outcome done
    assert_equal "$status" 1
    assert_output --partial "symlink"
    assert [ -d "$PROJECT/.agents/memory/work/active/20261213-124500-01-thing" ]
}

@test "a merged branch rewound past its merged head is refused" {
    seed_repo
    seed_active
    git -C "$PROJECT" branch feat/thing
    git -C "$PROJECT" -c user.email=t@t -c user.name=t commit -q --allow-empty -m later
    merged_head="$(git -C "$PROJECT" rev-parse main)"
    GH_PRS='[{"number":7,"state":"MERGED","headRefOid":"'"$merged_head"'","mergedAt":"2026-12-23T10:00:00Z"}]' \
        run bash "$ARCHIVE" --project "$PROJECT" --root 20261213-124500-01-thing \
        --outcome done --branch feat/thing
    assert_equal "$status" 1
    assert_output --partial "does not hold its merged head"
    git -C "$PROJECT" rev-parse --verify -q refs/heads/feat/thing >/dev/null
}
