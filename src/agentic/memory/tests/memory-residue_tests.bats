#!/usr/bin/env bats
# =============================================================================
# src/agentic/memory/tests/memory-residue_tests.bats
# Tests for the memory-residue wrapper: mcp-meta, the wrapper's failure paths,
# and one real classification through the CLI. The classifier's own rules are
# unit-tested in tools/memory-residue/test_memory_residue.py.
# =============================================================================

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  MODULE_DIR="$(cd "$TEST_DIR/.." && pwd)"
  TOOL="$MODULE_DIR/tools/memory-residue/memory-residue.mcp.sh"
  BASH="$(command -v bash)"

  export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
  export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
  export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=commit.gpgsign GIT_CONFIG_VALUE_0=false
  export GIT_CONFIG_KEY_1=tag.gpgSign GIT_CONFIG_VALUE_1=false

  # No `origin` remote: discovery is skipped, so no test reaches the network.
  REPO="$BATS_TEST_TMPDIR/repo"
  git init -q -b main "$REPO"
  mkdir -p "$REPO/.agents/memory/latent/ADRs"
  printf 'v1\n' >"$REPO/.agents/memory/latent/ADRs/20260101000000-a-note.md"
  git -C "$REPO" add -A
  git -C "$REPO" commit -q -m first
  # A resolvable base ref: without one every candidate is correctly `unknown`.
  git -C "$REPO" update-ref refs/remotes/origin/main "$(git -C "$REPO" rev-parse HEAD)"
  git -C "$REPO" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
}

@test "an unreadable base leaves the candidate unknown, never an orphan" {
  git -C "$REPO" update-ref -d refs/remotes/origin/main
  printf 'v2\n' >"$REPO/.agents/memory/latent/ADRs/20260101000000-a-note.md"

  run "$BASH" "$TOOL" --cwd "$REPO"

  assert_success
  assert_output --partial "unknown"
  refute_output --partial "**orphan**"
}

@test "mcp-meta declares memory-residue with a usable schema" {
  command -v python3 &>/dev/null || skip "python3 not installed"

  run "$BASH" "$TOOL" mcp-meta

  assert_success
  echo "$output" | python3 -c '
import json, sys
meta = json.load(sys.stdin)
assert meta["name"] == "memory-residue", meta
assert meta["description"], meta
assert meta["parameters"]["required"] == ["args"], meta
'
}

@test "a clean vault reports no unpublished notes" {
  run "$BASH" "$TOOL" --cwd "$REPO"

  assert_success
  assert_output --partial "No unpublished notes"
}

@test "a modified note is reported as an orphan with its path" {
  printf 'v2\n' >"$REPO/.agents/memory/latent/ADRs/20260101000000-a-note.md"

  run "$BASH" "$TOOL" --cwd "$REPO"

  assert_success
  assert_output --partial "orphan"
  assert_output --partial ".agents/memory/latent/ADRs/20260101000000-a-note.md"
}

@test "--cwd takes a registered project name" {
  local proj="$BATS_TEST_TMPDIR/projects/named-repo"
  mkdir -p "$proj/.agents/memory/latent/ADRs"
  git init -q -b main "$proj"
  printf 'v1\n' >"$proj/.agents/memory/latent/ADRs/20260101000000-a-note.md"
  git -C "$proj" add -A
  git -C "$proj" commit -q -m first
  git -C "$proj" update-ref refs/remotes/origin/main "$(git -C "$proj" rev-parse HEAD)"
  git -C "$proj" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  printf 'v2\n' >"$proj/.agents/memory/latent/ADRs/20260101000000-a-note.md"
  local cfg="$BATS_TEST_TMPDIR/global.jsonc"
  printf '{"projects": ["%s"]}\n' "$proj" >"$cfg"

  run env DEV_BOT_GLOBAL_CONFIG="$cfg" "$BASH" "$TOOL" --cwd named-repo

  assert_success
  assert_output --partial "orphan"
  assert_output --partial ".agents/memory/latent/ADRs/20260101000000-a-note.md"
}

@test "--json lists the orphan under its bucket" {
  printf 'v2\n' >"$REPO/.agents/memory/latent/ADRs/20260101000000-a-note.md"

  run "$BASH" "$TOOL" --cwd "$REPO" --json

  assert_success
  echo "$output" | python3 -c '
import json, sys
payload = json.load(sys.stdin)
assert [o["path"] for o in payload["orphans"]] == [
    ".agents/memory/latent/ADRs/20260101000000-a-note.md"
], payload
assert payload["pending"] == [] and payload["landed"] == [], payload
'
}

@test "a bad argument exits 2" {
  run "$BASH" "$TOOL" --nonsense

  assert_failure 2
}

@test "the wrapper reports a missing implementation instead of failing silently" {
  local iso_dir
  iso_dir="$(mktemp -d "$BATS_TEST_TMPDIR/iso.XXXXXX")"
  cp "$TOOL" "$iso_dir/memory-residue.mcp.sh"

  run "$BASH" "$iso_dir/memory-residue.mcp.sh" --cwd "$REPO"

  assert_failure
  assert_output --partial "memory-residue.py not found"
}
