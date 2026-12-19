#!/usr/bin/env bats
# =============================================================================
# src/agentic/git/tests/git-commit_tests.bats
# Guards the safety contract: only the named paths land, a foreign staged entry
# stays out, the message must exist, and --fixup writes git's own marker.
# =============================================================================

setup() {
    bats_load_library bats-support
    bats_load_library bats-assert

    TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
    MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
    TOOL="$MODULE_DIR/tools/git-commit.mcp.sh"

    command -v python3 >/dev/null || skip "python3 not installed"

    REPO="$BATS_TEST_TMPDIR/repo"
    mkdir -p "$REPO"
    git -C "$REPO" init -q --initial-branch=main
    git -C "$REPO" config user.email "test@test.com"
    git -C "$REPO" config user.name "Test"
    git -C "$REPO" config commit.gpgsign false
    echo "one" >"$REPO/one.txt"
    echo "two" >"$REPO/two.txt"
    git -C "$REPO" add -A
    git -C "$REPO" commit -q -m "initial"

    MSG="$BATS_TEST_TMPDIR/msg.txt"
    printf 'test: a message\n\nProblems:\n- a\n\nSolutions:\n- b\n' >"$MSG"
}

@test "mcp-meta describes the tool" {
    run bash "$TOOL" mcp-meta
    assert_success
    assert_output --partial '"name":"git-commit"'
    assert_output --partial 'never a whole tree'
}

@test "it commits the named path and prints the new commit" {
    echo "changed" >>"$REPO/one.txt"
    run bash "$TOOL" --message-file "$MSG" --cwd "$REPO" one.txt
    assert_success
    assert_output --partial "test: a message"
    git -C "$REPO" log -1 --format=%s | grep -q "test: a message"
}

@test "--cwd takes a registered project name" {
    local proj="$BATS_TEST_TMPDIR/projects/named-repo"
    mkdir -p "$proj"
    git -C "$proj" init -q --initial-branch=main
    git -C "$proj" config user.email "test@test.com"
    git -C "$proj" config user.name "Test"
    git -C "$proj" config commit.gpgsign false
    echo "one" >"$proj/one.txt"
    git -C "$proj" add -A && git -C "$proj" commit -q -m "initial"
    echo "changed" >>"$proj/one.txt"
    local cfg="$BATS_TEST_TMPDIR/global.jsonc"
    printf '{"projects": ["%s"]}\n' "$proj" >"$cfg"

    run env DEV_BOT_GLOBAL_CONFIG="$cfg" bash "$TOOL" --message-file "$MSG" --cwd named-repo one.txt

    assert_success
    git -C "$proj" log -1 --format=%s | grep -q "test: a message"
}

@test "an unstaged sibling never rides along" {
    echo "changed" >>"$REPO/one.txt"
    echo "sibling" >>"$REPO/two.txt"
    run bash "$TOOL" --message-file "$MSG" --cwd "$REPO" one.txt
    assert_success
    run git -C "$REPO" show --stat --format= HEAD
    assert_output --partial "one.txt"
    refute_output --partial "two.txt"
}

@test "a staged foreign entry stays out of the commit" {
    echo "foreign" >>"$REPO/two.txt"
    git -C "$REPO" add two.txt
    echo "changed" >>"$REPO/one.txt"
    run bash "$TOOL" --message-file "$MSG" --cwd "$REPO" one.txt
    assert_success
    run git -C "$REPO" show --stat --format= HEAD
    refute_output --partial "two.txt"
}

@test "--fixup writes git's marker against the target" {
    echo "changed" >>"$REPO/one.txt"
    target="$(git -C "$REPO" rev-parse --short HEAD)"
    run bash "$TOOL" --fixup "$target" --cwd "$REPO" one.txt
    assert_success
    git -C "$REPO" log -1 --format=%s | grep -q "^fixup!"
}

@test "no message is a usage error" {
    echo "changed" >>"$REPO/one.txt"
    run bash "$TOOL" --cwd "$REPO" one.txt
    assert_equal "$status" 2
    assert_output --partial "exactly one of"
}

@test "an empty message file is a usage error" {
    : >"$BATS_TEST_TMPDIR/empty.txt"
    run bash "$TOOL" --message-file "$BATS_TEST_TMPDIR/empty.txt" --cwd "$REPO" one.txt
    assert_equal "$status" 2
    assert_output --partial "empty"
}

@test "--fixup with -m is refused" {
    run bash "$TOOL" --fixup abc123 -m "x" --cwd "$REPO" one.txt
    assert_equal "$status" 2
    assert_output --partial "--fixup writes its own message"
}

@test "help states that --fixup takes no -m" {
    run bash "$TOOL" --help
    assert_success
    # argparse wraps its help across lines; flatten before matching.
    run bash -c 'printf "%s" "$1" | tr "\n" " " | tr -s " " | grep -qF "takes no -m/--message-file"' _ "$output"
    assert_success
}

@test "mcp-meta states that --fixup takes no -m" {
    run bash "$TOOL" mcp-meta
    assert_success
    assert_output --partial "--fixup <sha> (no -m"
    assert_output --partial "reword:<sha> refused"
}

@test "--fixup amend:<sha> commits without an editor" {
    echo "changed" >>"$REPO/one.txt"
    echo "sibling" >>"$REPO/two.txt"
    target="$(git -C "$REPO" rev-parse --short HEAD)"
    # GIT_EDITOR=false turns a missing --no-edit into a failure, not a hang.
    run env GIT_EDITOR=false bash "$TOOL" --fixup "amend:$target" --cwd "$REPO" one.txt
    assert_success
    git -C "$REPO" log -1 --format=%s | grep -q "^amend!"
    run git -C "$REPO" show --stat --format= HEAD
    assert_output --partial "one.txt"
    refute_output --partial "two.txt"
}

@test "--fixup reword:<sha> is refused naming the git command" {
    echo "changed" >>"$REPO/one.txt"
    target="$(git -C "$REPO" rev-parse --short HEAD)"
    run bash "$TOOL" --fixup "reword:$target" --cwd "$REPO" one.txt
    assert_equal "$status" 2
    assert_output --partial "git commit --fixup=reword:<sha>"
    run git -C "$REPO" log -1 --format=%s
    assert_output "initial"
}

@test "--fixup reword:<sha> without paths still names the git command" {
    target="$(git -C "$REPO" rev-parse --short HEAD)"
    run bash "$TOOL" --fixup "reword:$target" --cwd "$REPO"
    assert_equal "$status" 2
    assert_output --partial "git commit --fixup=reword:<sha>"
}

@test "no paths is a usage error" {
    run bash "$TOOL" -m "test: a message" --cwd "$REPO"
    assert_equal "$status" 2
    assert_output --partial "name at least one path"
}

@test "a directory pathspec is refused instead of staging the tree" {
    mkdir -p "$REPO/sub"
    echo "inside" >"$REPO/sub/inner.txt"
    run bash "$TOOL" --message-file "$MSG" --cwd "$REPO" sub
    assert_equal "$status" 2
    assert_output --partial "whole-tree pathspec"
    run git -C "$REPO" log -1 --format=%s
    assert_output "initial"
}

@test "a staged rename commits both of its sides" {
    git -C "$REPO" mv one.txt renamed.txt
    run bash "$TOOL" --whole-rename --message-file "$MSG" --cwd "$REPO" renamed.txt
    assert_success
    # The commit carries the rename, not just the new name: the old path's
    # deletion belongs to the caller's own move.
    run git -C "$REPO" show --name-status -M --format= HEAD
    assert_output --partial "renamed.txt"
    assert_output --partial "one.txt"
    run git -C "$REPO" status --porcelain
    assert_output ""
}

@test "another agent's staged rename does not ride along" {
    git -C "$REPO" mv two.txt two-renamed.txt
    echo "changed" >>"$REPO/one.txt"
    run bash "$TOOL" --whole-rename --message-file "$MSG" --cwd "$REPO" one.txt
    assert_success
    run git -C "$REPO" show --name-status --format= HEAD
    assert_output --partial "one.txt"
    refute_output --partial "two-renamed.txt"
    # The foreign rename is still staged, exactly as it was left.
    run git -C "$REPO" status --porcelain
    assert_output "R  two.txt -> two-renamed.txt"
}

@test "a rename whose content was rewritten still commits both sides" {
    git -C "$REPO" mv one.txt renamed.txt
    # Rewritten far enough to fall below git's rename threshold once staged.
    seq 100 140 >"$REPO/renamed.txt"
    run bash "$TOOL" --whole-rename --message-file "$MSG" --cwd "$REPO" renamed.txt
    assert_success
    run git -C "$REPO" status --porcelain
    assert_output ""
}

@test "another agent's staged deletion is not mistaken for our rename" {
    # Their deletion, staged; the file itself is still in the worktree.
    git -C "$REPO" rm -q --cached one.txt
    # Our new file is a byte-for-byte copy — rename detection would pair them.
    cp "$REPO/one.txt" "$REPO/one-copy.txt"
    run bash "$TOOL" --message-file "$MSG" --cwd "$REPO" one-copy.txt
    assert_success
    run git -C "$REPO" show --name-status --format= HEAD
    assert_output --partial "one-copy.txt"
    refute_output --partial "one.txt"
    run git -C "$REPO" status --porcelain
    assert_output --partial "D  one.txt"
}

@test "a rename named through a subdirectory --cwd commits both sides" {
    mkdir -p "$REPO/sub"
    echo "inner" >"$REPO/sub/inner.txt"
    git -C "$REPO" add sub/inner.txt
    git -C "$REPO" commit -q -m "inner"
    git -C "$REPO" mv sub/inner.txt sub/moved.txt
    run bash "$TOOL" --whole-rename --message-file "$MSG" --cwd "$REPO/sub" moved.txt
    assert_success
    run git -C "$REPO" status --porcelain
    assert_output ""
}

@test "an absolute named path at the repository root commits both sides" {
    git -C "$REPO" mv one.txt renamed.txt
    run bash "$TOOL" --whole-rename --message-file "$MSG" --cwd "$REPO" "$REPO/renamed.txt"
    assert_success
    run git -C "$REPO" status --porcelain
    assert_output ""
}

@test "a symlinked checkout path still commits both sides" {
    git -C "$REPO" mv one.txt renamed.txt
    # The alias resolves to the same repo; git reports the resolved toplevel.
    ln -s "$REPO" "$BATS_TEST_TMPDIR/alias"
    run bash "$TOOL" --whole-rename --message-file "$MSG" --cwd "$BATS_TEST_TMPDIR/alias" \
        "$BATS_TEST_TMPDIR/alias/renamed.txt"
    assert_success
    run git -C "$REPO" status --porcelain
    assert_output ""
}

@test "a rename of a tracked symlink commits both sides" {
    ln -s two.txt "$REPO/link.txt"
    git -C "$REPO" add link.txt
    git -C "$REPO" commit -q -m "link"
    git -C "$REPO" mv link.txt moved-link.txt
    run bash "$TOOL" --whole-rename --message-file "$MSG" --cwd "$REPO" "$REPO/moved-link.txt"
    assert_success
    run git -C "$REPO" status --porcelain
    assert_output ""
}

@test "without --whole-rename a staged rename keeps its old path staged" {
    # Another agent's move: naming its target must not commit their deletion.
    git -C "$REPO" mv one.txt theirs.txt
    echo "changed" >>"$REPO/theirs.txt"
    run bash "$TOOL" --message-file "$MSG" --cwd "$REPO" theirs.txt
    assert_success
    run git -C "$REPO" status --porcelain
    assert_output --partial "D  one.txt"
}

@test "a bare dot is refused" {
    echo "changed" >>"$REPO/one.txt"
    run bash "$TOOL" --message-file "$MSG" --cwd "$REPO" .
    assert_equal "$status" 2
    assert_output --partial "whole-tree pathspec"
}

@test "an explicitly named staged deletion is committed" {
    git -C "$REPO" rm -q one.txt
    run bash "$TOOL" --message-file "$MSG" --cwd "$REPO" one.txt
    assert_success
    # git add refuses a path that is gone, but the commit pathspec still carries
    # the staged deletion — dropping it would commit nothing and leave it behind.
    run git -C "$REPO" show --name-status --format= HEAD
    assert_output --partial "one.txt"
    run git -C "$REPO" status --porcelain
    assert_output ""
}

@test "a path git never carried is still refused" {
    run bash "$TOOL" --message-file "$MSG" --cwd "$REPO" never-existed.txt
    assert_failure
    assert_output --partial "git add failed"
}

@test "repeated -m keeps the subject and joins the paragraphs" {
    echo "changed" >>"$REPO/one.txt"
    run bash "$TOOL" --cwd "$REPO" -m "feat: subject line" -m "body paragraph" one.txt
    assert_success
    run git -C "$REPO" log -1 --format=%s
    assert_output "feat: subject line"
    run git -C "$REPO" log -1 --format=%b
    assert_output --partial "body paragraph"
}

@test "a tracked path matched by .gitignore is still staged" {
    printf 'ignored/\n' >"$REPO/.gitignore"
    git -C "$REPO" add .gitignore && git -C "$REPO" commit -q -m ignore
    mkdir -p "$REPO/ignored"
    echo "note" >"$REPO/ignored/note.md"
    git -C "$REPO" add -f ignored/note.md && git -C "$REPO" commit -q -m add
    echo "changed" >>"$REPO/ignored/note.md"

    run bash "$TOOL" --cwd "$REPO" -m "docs: update tracked note" ignored/note.md

    assert_success
    run git -C "$REPO" log -1 --format=%s
    assert_output "docs: update tracked note"
}

@test "an empty -m is a usage error" {
    echo "changed" >>"$REPO/one.txt"
    run bash "$TOOL" --cwd "$REPO" -m "" one.txt
    assert_equal "$status" 2
    assert_output --partial "commit message is empty"
}
