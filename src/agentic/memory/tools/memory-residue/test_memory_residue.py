#!/usr/bin/env python3
"""Unit tests for memory-residue.py.

Every fixture is a real, throwaway git repository: the classifier's whole job is
reading refs, so a mock would test nothing. No network, no `gh`.

Usage:
    python3 -m unittest test_memory_residue -v
"""

import importlib.util
import io
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch

_MODULE_PATH = Path(__file__).resolve().parent / "memory-residue.py"
_spec = importlib.util.spec_from_file_location("memory_residue", _MODULE_PATH)
assert _spec is not None and _spec.loader is not None, f"cannot load {_MODULE_PATH}"
memory_residue = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(memory_residue)

NOTE = ".agents/memory/latent/ADRs/20260101000000-a-note.md"
OTHER_NOTE = ".agents/memory/latent/learnings/20260101000001-another.md"

ENV = {
    **os.environ,
    "GIT_AUTHOR_NAME": "test",
    "GIT_AUTHOR_EMAIL": "test@example.com",
    "GIT_COMMITTER_NAME": "test",
    "GIT_COMMITTER_EMAIL": "test@example.com",
    "GIT_CONFIG_COUNT": "2",
    "GIT_CONFIG_KEY_0": "commit.gpgsign",
    "GIT_CONFIG_VALUE_0": "false",
    "GIT_CONFIG_KEY_1": "tag.gpgSign",
    "GIT_CONFIG_VALUE_1": "false",
}


class Fixture(unittest.TestCase):
    """A repo with one committed vault note and a committed source file."""

    def setUp(self):
        self.repo = Path(tempfile.mkdtemp(prefix="memory-residue-"))
        self.addCleanup(shutil.rmtree, self.repo, True)
        git("init", "-b", "main", cwd=self.repo)
        self.write(NOTE, "v1\n")
        self.write("src/app.py", "print('v1')\n")
        self.commit("first")
        self.head = self.rev("HEAD")
        git("update-ref", "refs/remotes/origin/main", self.head, cwd=self.repo)
        git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main", cwd=self.repo)

    def write(self, rel, content):
        path = self.repo / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content)

    def commit(self, message):
        git("add", "-A", cwd=self.repo)
        git("commit", "-m", message, cwd=self.repo)
        return self.rev("HEAD")

    def rev(self, ref):
        return git("rev-parse", ref, cwd=self.repo).strip()

    def publish_on(self, branch, content, pr=None):
        """Commit `content` as the note on a branch, then return the repo to v1."""
        self.write(NOTE, content)
        sha = self.commit(f"{branch} note")
        git("update-ref", f"refs/remotes/origin/{branch}", sha, cwd=self.repo)
        git("reset", "--hard", self.head, cwd=self.repo)
        if pr is not None:
            return [(pr, branch)]
        return []

    def scan(self, prs=(), argv=()):
        return memory_residue.scan(self.repo, list(prs), True, *argv)

    def run_cli(self, *args):
        out = io.StringIO()
        with redirect_stdout(out):
            try:
                code = memory_residue.main(["--cwd", str(self.repo), *args])
            except SystemExit as exit_:
                code = exit_.code  # argparse's bad-argument path
        return code, out.getvalue()


def git(*args, cwd):
    return subprocess.run(
        ["git", "-C", str(cwd), *args],
        capture_output=True,
        text=True,
        check=True,
        env=ENV,
    ).stdout


class ResidueTest(Fixture):
    def test_a_clean_checkout_has_no_residue(self):
        residue = self.scan()
        self.assertEqual(residue.orphans, [])
        self.assertEqual(residue.pending, [])
        self.assertEqual(residue.landed, [])

    def test_a_modified_note_is_an_orphan(self):
        self.write(NOTE, "v2\n")
        orphans = self.scan().orphans
        self.assertEqual([(o.path, o.state) for o in orphans], [(NOTE, "modified")])

    def test_an_untracked_note_is_an_orphan(self):
        self.write(OTHER_NOTE, "new\n")
        orphans = self.scan().orphans
        self.assertEqual([(o.path, o.state) for o in orphans], [(OTHER_NOTE, "untracked")])

    def test_a_deleted_note_is_an_orphan(self):
        (self.repo / NOTE).unlink()
        orphans = self.scan().orphans
        self.assertEqual([(o.path, o.state) for o in orphans], [(NOTE, "deleted")])

    def test_a_note_already_on_the_default_branch_is_landed(self):
        self.publish_on("pending-work", "v2\n")
        git("update-ref", "refs/remotes/origin/main", self.rev("refs/remotes/origin/pending-work"), cwd=self.repo)
        self.write(NOTE, "v2\n")
        residue = self.scan()
        self.assertEqual(residue.orphans, [])
        self.assertEqual([e.path for e in residue.landed], [NOTE])

    def test_a_note_held_by_an_open_memory_pr_is_pending(self):
        prs = self.publish_on("chore/commit-memories-20260101-000000-1", "v2\n", pr=289)
        self.write(NOTE, "v2\n")
        residue = self.scan(prs)
        self.assertEqual(residue.orphans, [])
        self.assertEqual([(e.path, e.pr) for e in residue.pending], [(NOTE, 289)])

    def test_a_branch_that_is_not_a_memory_pr_does_not_cover_a_note(self):
        self.publish_on("feat/unrelated", "v2\n")
        self.write(NOTE, "v2\n")
        self.assertEqual([e.path for e in self.scan().orphans], [NOTE])

    def test_a_dirty_file_outside_the_vault_is_ignored(self):
        self.write("src/app.py", "print('v2')\n")
        residue = self.scan()
        self.assertEqual(residue.orphans, [])
        self.assertEqual(residue.pending, [])
        self.assertEqual(residue.landed, [])

    def test_an_orphan_outranks_pending_and_landed(self):
        self.write(NOTE, "v3\n")
        prs = self.publish_on("chore/commit-memories-20260101-000000-1", "v2\n", pr=289)
        self.write(NOTE, "v3\n")
        residue = self.scan(prs)
        self.assertEqual([e.path for e in residue.orphans], [NOTE])
        self.assertEqual(residue.pending, [])

    def test_a_deletion_the_default_branch_already_lacks_is_not_published(self):
        """A local-only note deleted again is back at the base: nothing to publish."""
        self.write(OTHER_NOTE, "new\n")
        self.commit("second")
        (self.repo / OTHER_NOTE).unlink()
        residue = self.scan()
        self.assertEqual(residue.orphans, [])
        self.assertEqual([(e.path, e.state) for e in residue.landed], [(OTHER_NOTE, "deleted")])

    def test_a_deletion_is_not_held_by_an_unrelated_memory_pr(self):
        prs = self.publish_on("chore/commit-memories-20260101-000000-1", "v2\n", pr=289)
        (self.repo / NOTE).unlink()
        git("reset", "--hard", self.head, cwd=self.repo)
        (self.repo / NOTE).unlink()
        residue = self.scan(prs)
        self.assertEqual([(e.path, e.state) for e in residue.orphans], [(NOTE, "deleted")])
        self.assertEqual(residue.pending, [])

    def test_a_copy_keeps_the_source_it_was_copied_from(self):
        """`C` shares the record shape with `R` but removes nothing."""
        payload = (
            "C  .agents/memory/latent/ADRs/b.md\0"
            ".agents/memory/latent/ADRs/a.md\0"
        )
        with patch.object(memory_residue, "run", return_value=payload):
            entries = memory_residue.status_entries(self.repo, [".agents/memory"])
        self.assertEqual(
            [(e.path, e.state) for e in entries],
            [(".agents/memory/latent/ADRs/b.md", "copied")],
        )

    def test_a_memories_pull_request_is_its_title_not_its_branch(self):
        git("remote", "add", "origin", "/nonexistent/repo.git", cwd=self.repo)
        page = [
            {"number": 7, "headRefName": "chore/commit-memories-anything", "title": "feat: reuse the branch"},
            {"number": 8, "headRefName": "some-branch", "title": "chore(agents): commit memories and lessons learned"},
        ]
        with patch.object(memory_residue, "gh", return_value=(json.dumps(page), "")):
            prs, problem = memory_residue.discover_prs(self.repo)
        self.assertEqual(prs, [(8, "some-branch")])
        self.assertEqual(problem, "")

    def test_a_removed_vault_directory_still_reports_its_tracked_deletions(self):
        """A pathspec reports a deletion even when the directory itself is gone."""
        shutil.rmtree(self.repo / ".agents/memory")
        residue = self.scan()
        self.assertEqual([(e.path, e.state) for e in residue.orphans], [(NOTE, "deleted")])

    def test_a_dangling_symlink_is_never_read_as_a_removal(self):
        link = self.repo / OTHER_NOTE
        link.parent.mkdir(parents=True, exist_ok=True)
        os.symlink("missing-target.md", link)
        residue = self.scan()
        reported = [(e.path, e.state) for e in residue.orphans + residue.unknown]
        self.assertIn((OTHER_NOTE, "untracked"), reported)
        self.assertNotIn("deleted", [state for _, state in reported])

    def test_a_remote_that_is_not_origin_proves_nothing_about_pull_requests(self):
        git("remote", "add", "upstream", "/nonexistent/repo.git", cwd=self.repo)
        prs, problem = memory_residue.discover_prs(self.repo)
        self.assertEqual(prs, [])
        self.assertIn("not named origin", problem)

    def test_an_unreadable_ref_is_unknown_never_absent(self):
        with patch.object(memory_residue, "run", return_value=None):
            state, _ = memory_residue.ref_state(self.repo, "HEAD", NOTE)
        self.assertEqual(state, "error")

    def test_a_note_replaced_by_a_symlink_is_never_published_through_it(self):
        (self.repo / NOTE).unlink()
        target = self.repo / "elsewhere.md"
        target.write_text("foreign content\n")
        os.symlink(target, self.repo / NOTE)
        residue = self.scan()
        self.assertEqual(residue.orphans, [])
        self.assertEqual([(e.path, e.state) for e in residue.unknown], [(NOTE, "modified")])

    def test_an_unusable_pull_request_row_proves_nothing(self):
        git("remote", "add", "origin", "/nonexistent/repo.git", cwd=self.repo)
        page = [{"number": "not-a-number", "headRefName": "x", "title": "chore(agents): commit memories and lessons learned"}]
        with patch.object(memory_residue, "gh", return_value=(json.dumps(page), "")):
            prs, problem = memory_residue.discover_prs(self.repo)
        self.assertEqual(prs, [])
        self.assertIn("unusable", problem)

    def test_a_truncated_pull_request_page_proves_nothing(self):
        git("remote", "add", "origin", "/nonexistent/repo.git", cwd=self.repo)
        page = [{"number": n, "headRefName": "feat/x"} for n in range(201)]
        with patch.object(memory_residue, "gh", return_value=(json.dumps(page), "")):
            prs, problem = memory_residue.discover_prs(self.repo)
        self.assertEqual(prs, [])
        self.assertIn("nothing is proven", problem)

    def test_every_entry_carries_the_stream_that_owns_it(self):
        store_note = "storage/global-memories/docker/20260101000002-a-lesson.md"
        self.write(NOTE, "v2\n")
        self.write(store_note, "lesson\n")
        orphans = {e.path: e.stream for e in self.scan().orphans}
        self.assertEqual(orphans.get(NOTE), "vault")
        self.assertEqual(orphans.get(store_note), "global")

    def test_a_rename_reports_the_new_path_and_the_source_removal(self):
        """`-z` puts the source in its own NUL field: a record, and a removal to stage."""
        (self.repo / OTHER_NOTE).parent.mkdir(parents=True, exist_ok=True)
        git("mv", NOTE, OTHER_NOTE, cwd=self.repo)
        orphans = self.scan().orphans
        self.assertEqual(
            [(o.path, o.state) for o in orphans],
            [(OTHER_NOTE, "renamed"), (NOTE, "deleted")],
        )

    def test_an_unreadable_base_ref_makes_candidates_unknown(self):
        """A pruned origin/<default> must never turn a landed note into an orphan."""
        self.write(NOTE, "v2\n")
        git("update-ref", "-d", "refs/remotes/origin/main", cwd=self.repo)
        residue = self.scan()
        self.assertEqual(residue.orphans, [])
        self.assertEqual([(e.path, e.state) for e in residue.unknown], [(NOTE, "modified")])

    def test_a_failed_pull_request_listing_proves_nothing(self):
        self.write(NOTE, "v2\n")
        residue = memory_residue.scan(self.repo, [], False)
        self.assertEqual(residue.orphans, [])
        self.assertEqual([e.path for e in residue.unknown], [NOTE])

    def test_an_unfetchable_memories_branch_makes_candidates_unknown(self):
        git("remote", "add", "origin", "/nonexistent/repo.git", cwd=self.repo)
        self.write(NOTE, "v2\n")
        residue = self.scan([(289, "chore/commit-memories-20260101-000000-1")])
        self.assertEqual(residue.orphans, [])
        self.assertEqual([e.path for e in residue.unknown], [NOTE])

    def test_a_stale_base_ref_is_refreshed_before_it_is_trusted(self):
        bare = self.repo.parent / "base-origin.git"
        self.addCleanup(shutil.rmtree, bare, True)
        git("init", "--bare", "-b", "main", str(bare), cwd=self.repo)
        git("remote", "add", "origin", str(bare), cwd=self.repo)
        git("push", "-q", "origin", "main", cwd=self.repo)
        # The note lands on the remote's main while this checkout's ref stays old.
        self.write(NOTE, "v2\n")
        landed = self.commit("v2")
        git("push", "-q", "origin", "main", cwd=self.repo)
        git("update-ref", "refs/remotes/origin/main", self.head, cwd=self.repo)
        git("reset", "-q", "--hard", self.head, cwd=self.repo)
        self.write(NOTE, "v2\n")
        residue = self.scan()
        self.assertEqual(residue.orphans, [])
        self.assertEqual([e.path for e in residue.landed], [NOTE])
        self.assertNotEqual(landed, self.head)

    def test_an_unresolved_conflict_is_never_publishable(self):
        payload = "UU .agents/memory/latent/ADRs/20260101000000-a-note.md\0"
        with patch.object(memory_residue, "run", return_value=payload):
            entries = memory_residue.status_entries(self.repo, [".agents/memory"])
        self.assertEqual([(e.path, e.state) for e in entries], [(NOTE, "conflicted")])

        with patch.object(
            memory_residue, "status_entries", return_value=[memory_residue.Entry(NOTE, "conflicted")]
        ):
            residue = self.scan()
        self.assertEqual(residue.orphans, [])
        self.assertEqual([e.path for e in residue.unknown], [NOTE])

    def test_a_file_git_cannot_read_is_unknown_not_deleted(self):
        self.write(NOTE, "v2\n")
        with patch.object(memory_residue, "worktree_blob", return_value=memory_residue.READ_ERROR):
            residue = self.scan()
        self.assertEqual(residue.orphans, [])
        self.assertEqual([e.path for e in residue.unknown], [NOTE])

    def test_a_failed_status_read_is_reported_never_called_clean(self):
        with patch.object(memory_residue, "status_entries", return_value=None):
            residue = self.scan()
        self.assertEqual(residue.orphans, [])
        self.assertTrue(residue.degraded)
        self.assertIn("could not read", memory_residue.format_markdown(residue))

    def test_a_stale_memories_ref_is_refreshed_before_it_is_trusted(self):
        bare = self.repo.parent / "origin.git"
        self.addCleanup(shutil.rmtree, bare, True)
        git("init", "--bare", "-b", "main", str(bare), cwd=self.repo)
        git("remote", "add", "origin", str(bare), cwd=self.repo)
        git("push", "-q", "origin", "main", cwd=self.repo)
        branch = "chore/commit-memories-20260101-000000-1"
        git("checkout", "-q", "-b", branch, cwd=self.repo)
        self.write(NOTE, "v2\n")
        v2 = self.commit("v2")
        git("push", "-q", "origin", branch, cwd=self.repo)
        # The pull request moves on, and this checkout's ref does not follow.
        self.write(NOTE, "v3\n")
        git("add", "-A", cwd=self.repo)
        git("commit", "-q", "-m", "v3", cwd=self.repo)
        git("push", "-q", "origin", branch, cwd=self.repo)
        git("update-ref", f"refs/remotes/origin/{branch}", v2, cwd=self.repo)
        git("checkout", "-q", "main", cwd=self.repo)
        git("reset", "-q", "--hard", self.head, cwd=self.repo)
        self.write(NOTE, "v3\n")
        residue = self.scan([(289, branch)])
        self.assertEqual(residue.orphans, [])
        self.assertEqual([(e.path, e.pr) for e in residue.pending], [(NOTE, 289)])

    def test_the_default_branch_is_read_from_origin_head(self):
        git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/develop", cwd=self.repo)
        git("update-ref", "refs/remotes/origin/develop", self.head, cwd=self.repo)
        self.write(NOTE, "v2\n")
        sha = self.commit("v2")
        git("update-ref", "refs/remotes/origin/develop", sha, cwd=self.repo)
        git("reset", "--hard", self.head, cwd=self.repo)
        self.write(NOTE, "v2\n")
        residue = self.scan()
        self.assertEqual([e.path for e in residue.landed], [NOTE])
        self.assertEqual(residue.orphans, [])

    def test_a_renamed_default_branch_is_read_from_the_remote(self):
        """A stale local origin/HEAD must not turn merged notes into orphans."""
        bare = self.repo.parent / "renamed-origin.git"
        self.addCleanup(shutil.rmtree, bare, True)
        git("init", "--bare", "-b", "trunk", str(bare), cwd=self.repo)
        git("branch", "-m", "trunk", cwd=self.repo)
        git("remote", "add", "origin", str(bare), cwd=self.repo)
        git("push", "-q", "origin", "trunk", cwd=self.repo)
        # The local symref still names the old default.
        git("update-ref", "refs/remotes/origin/trunk", self.head, cwd=self.repo)
        git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main", cwd=self.repo)
        self.write(NOTE, "v2\n")
        git("add", "-A", cwd=self.repo)
        merged = self.commit("v2")
        git("push", "-q", "origin", "trunk", cwd=self.repo)
        git("reset", "-q", "--hard", self.head, cwd=self.repo)
        self.write(NOTE, "v2\n")
        residue = self.scan()
        self.assertEqual(residue.orphans, [])
        self.assertEqual([e.path for e in residue.landed], [NOTE])
        self.assertNotEqual(merged, self.head)

    def test_a_cached_origin_head_is_not_trusted_when_the_remote_cannot_answer(self):
        """The cache survives a rename: with an origin to ask, it proves nothing."""
        git("remote", "add", "origin", "/nonexistent/repo.git", cwd=self.repo)
        self.write(NOTE, "v2\n")
        residue = self.scan()
        self.assertEqual(residue.orphans, [])
        self.assertEqual([e.path for e in residue.unknown], [NOTE])

    def test_an_unreadable_default_branch_is_reported_and_never_guessed(self):
        git("symbolic-ref", "--delete", "refs/remotes/origin/HEAD", cwd=self.repo)
        name, problem = memory_residue.default_branch(self.repo)
        self.assertIsNone(name)
        self.assertIn("no origin remote", problem)

    def test_a_staged_copy_does_not_hide_a_newer_working_tree_edit(self):
        """A publish copies the working tree, so v3 is the content that goes out."""
        prs = self.publish_on("chore/commit-memories-20260101-000000-1", "v2\n", pr=289)
        self.write(NOTE, "v2\n")
        git("add", NOTE, cwd=self.repo)
        self.write(NOTE, "v3\n")
        residue = self.scan(prs)
        self.assertEqual([e.path for e in residue.orphans], [NOTE])
        self.assertEqual(residue.pending, [])

    def test_a_staged_edit_the_working_tree_no_longer_carries_is_not_residue(self):
        self.write(NOTE, "v2\n")
        git("add", NOTE, cwd=self.repo)
        git("checkout", "--", NOTE, cwd=self.repo)
        self.write(NOTE, "v2\n")
        git("add", NOTE, cwd=self.repo)
        git("checkout", "HEAD", "--", NOTE, cwd=self.repo)
        self.write(NOTE, "v1\n")  # worktree back to HEAD; only the index carries v2
        residue = self.scan()
        self.assertEqual(residue.orphans, [])
        self.assertEqual(residue.pending, [])
        self.assertEqual(residue.landed, [])

    def test_discovery_without_gh_is_reported_not_crashed(self):
        git("remote", "add", "origin", "/nonexistent/repo.git", cwd=self.repo)
        with patch.object(memory_residue.shutil, "which", return_value=None):
            prs, problem = memory_residue.discover_prs(self.repo)
        self.assertEqual(prs, [])
        self.assertIn("not installed", problem)


class OutputTest(Fixture):
    def test_json_lists_every_bucket(self):
        self.write(NOTE, "v2\n")
        code, out = self.run_cli("--json")
        self.assertEqual(code, 0)
        payload = json.loads(out)
        self.assertEqual([e["path"] for e in payload["orphans"]], [NOTE])
        self.assertEqual(payload["pending"], [])
        self.assertEqual(payload["landed"], [])

    def test_markdown_names_the_buckets_and_the_path(self):
        self.write(NOTE, "v2\n")
        code, out = self.run_cli()
        self.assertEqual(code, 0)
        self.assertIn("orphan", out)
        self.assertIn(NOTE, out)

    def test_a_clean_vault_says_so(self):
        _, out = self.run_cli()
        self.assertIn("no unpublished", out.lower())

    def test_a_bad_argument_exits_2(self):
        code, _ = self.run_cli("--nonsense")
        self.assertEqual(code, 2)

    def test_a_pr_argument_names_the_branch(self):
        prs = memory_residue.parse_prs(["289=chore/commit-memories-20260101-000000-1"])
        self.assertEqual(prs, [(289, "chore/commit-memories-20260101-000000-1")])

    def test_a_malformed_pr_argument_is_rejected(self):
        with self.assertRaises(ValueError):
            memory_residue.parse_prs(["not-a-pr"])


if __name__ == "__main__":
    unittest.main()
