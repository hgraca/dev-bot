#!/usr/bin/env python3
"""Unit tests for record-grades.py.

Covers the CSV contract the grade-tools skill relies on: canonical column
order, the project column, session-scoped -NN ids, column union with 0
backfill, notes quoting and line-break preservation, grade validation, the
rule that a 1-3 grade must be explained in the notes, devbot-root resolution,
and session-id resolution.

Usage:
    python3 -m unittest test_record_grades.py -v
"""

import contextlib
import csv
import importlib.util
import io
import os
import sqlite3
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

_MODULE_PATH = Path(__file__).resolve().parent / "record-grades.py"
_spec = importlib.util.spec_from_file_location("record_grades", _MODULE_PATH)
assert _spec is not None and _spec.loader is not None, f"cannot load {_MODULE_PATH}"
record_grades = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(record_grades)

# The reader keeps its own copy of the CSV contract. Loaded here so the two
# copies can be compared rather than trusted to a source comment.
_SHARED_PATH = Path(__file__).resolve().parents[5] / "_shared" / "tool_grades.py"
_shared_spec = importlib.util.spec_from_file_location("tool_grades_shared", _SHARED_PATH)
assert _shared_spec is not None and _shared_spec.loader is not None, f"cannot load {_SHARED_PATH}"
tool_grades_shared = importlib.util.module_from_spec(_shared_spec)
_shared_spec.loader.exec_module(tool_grades_shared)

NOW = "2026-01-02 03:04:05"
PROJECT = "Get-e/positioning-activities"


class RecordGradesTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = self._tmp.name
        # A project root two levels deep, so the derived name is deterministic.
        self.project_root = os.path.join(self.root, "Get-e", "positioning-activities")
        os.makedirs(self.project_root, exist_ok=True)
        self.csv_path = os.path.join(self.root, ".agents", "logs", "tools-grades.csv")

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def run_main(
        self,
        *args: str,
        session: str = "ses_test",
        now: str = NOW,
        actor: str | None = "devbot",
        silence: bool = True,
    ) -> int:
        argv = [
            "--devbot-root", self.root,
            "--project-root", self.project_root,
            "--now", now,
            "--session-id", session,
            *args,
        ]
        # Most tests do not care who wrote the row, so pin it rather than let
        # them depend on the ambient DEV_BOT_AGENT_NAME (or trip its WARN). Pass
        # actor=None to exercise the env-var fallback instead.
        if actor is not None:
            argv += ["--actor", actor]
        # A successful write now reports itself, so a test that is not asserting
        # on that line would otherwise spray it through the suite's output.
        if not silence:
            return record_grades.main(argv)
        with contextlib.redirect_stdout(io.StringIO()):
            return record_grades.main(argv)

    def run_main_stdout(self, *args: str, **kwargs) -> str:
        stdout = io.StringIO()
        with contextlib.redirect_stdout(stdout):
            self.run_main(*args, silence=False, **kwargs)
        return stdout.getvalue()

    def read_rows(self) -> list[list[str]]:
        with open(self.csv_path, newline="", encoding="utf-8") as fh:
            return list(csv.reader(fh))

    # ── file creation and row identity ───────────────────────────────────────

    def test_csv_lives_under_the_devbot_root_not_the_calling_project(self) -> None:
        self.run_main("--skill", "git-report=5")

        self.assertTrue(os.path.isfile(self.csv_path), self.csv_path)
        self.assertEqual(
            os.path.relpath(self.csv_path, self.root),
            os.path.join(".agents", "logs", "tools-grades.csv"),
        )
        # The calling project must not be where the row lands any more.
        self.assertFalse(os.path.exists(os.path.join(self.project_root, ".agents")))

    def test_column_order_puts_the_project_after_the_datetime(self) -> None:
        self.run_main("--notes", "graphify: marginal here", "--mcp", "graphify=2")

        header = self.read_rows()[0]
        self.assertEqual(header[:4], ["session_id", "datetime", "project", "notes"])
        self.assertEqual(header[5:], ["mcp:graphify"])

    def test_fresh_run_creates_header_and_first_row(self) -> None:
        self.run_main(
            "--notes", "graphify: marginal, grep covered it",
            "--mcp", "graphify=2",
            "--skill", "git-report=4",
        )

        header, first = self.read_rows()
        self.assertEqual(
            header,
            ["session_id", "datetime", "project", "notes", "actor", "mcp:graphify", "skill:git-report"],
        )
        self.assertEqual(
            first,
            ["ses_test-01", NOW, PROJECT, "graphify: marginal, grep covered it", "devbot", "2", "4"],
        )

    def test_second_run_in_same_session_increments_the_suffix(self) -> None:
        self.run_main("--notes", "git-report: glob substituted", "--skill", "git-report=3")
        self.run_main("--notes", "git-report: glob substituted", "--skill", "git-report=3")

        rows = self.read_rows()
        self.assertEqual(rows[1][0], "ses_test-01")
        self.assertEqual(rows[2][0], "ses_test-02")

    def test_a_different_session_starts_its_own_sequence(self) -> None:
        self.run_main("--notes", "git-report: glob substituted", "--skill", "git-report=3")
        self.run_main(
            "--notes", "git-report: glob substituted", "--skill", "git-report=3",
            session="ses_other",
        )

        rows = self.read_rows()
        self.assertEqual(rows[1][0], "ses_test-01")
        self.assertEqual(rows[2][0], "ses_other-01")

    def test_suffix_only_matches_its_own_session_prefix(self) -> None:
        # ses_a must not consume ses_a2's counter.
        self.run_main("--notes", "", session="ses_a2")
        self.run_main("--notes", "", session="ses_a")

        rows = self.read_rows()
        self.assertEqual(rows[1][0], "ses_a2-01")
        self.assertEqual(rows[2][0], "ses_a-01")

    # ── last-row helper ──────────────────────────────────────────────────────

    def last_row(self, *, session: str = "ses_test", actor: str = "devbot") -> str:
        return self.run_main_stdout("--last-row", session=session, actor=actor).strip()

    def test_last_row_prints_the_highest_matching_row(self) -> None:
        self.run_main("--notes", "", session="ses_test", actor="devbot")
        self.run_main("--notes", "", session="ses_test", actor="devbot")

        self.assertEqual(self.last_row(), "ses_test-02")

    def test_a_successful_write_reports_its_row_and_file(self) -> None:
        out = self.run_main_stdout("--mcp", "signoz=5", "--notes", "")

        self.assertIn("recorded ses_test-01", out)
        self.assertIn("tools-grades.csv", out)
        self.assertIn("mcp:signoz=5", out)
        self.assertIn("project: Get-e/positioning-activities", out)

    def test_silent_writes_the_row_and_prints_nothing(self) -> None:
        out = self.run_main_stdout("--mcp", "signoz=5", "--notes", "", "--silent")

        self.assertEqual(out.strip(), "")
        self.assertEqual(len(self.read_rows()), 2)  # header + the row

    def test_last_row_ignores_other_sessions_and_actors(self) -> None:
        self.run_main("--notes", "", session="ses_other", actor="devbot")
        self.run_main("--notes", "", session="ses_test", actor="reviewer")
        self.run_main("--notes", "", session="ses_test", actor="devbot")

        self.assertEqual(self.last_row(), "ses_test-02")
        self.assertEqual(self.last_row(actor="reviewer"), "ses_test-01")

    def test_last_row_matches_the_actor_case_insensitively(self) -> None:
        # Written the way a pre-rename row was: the comparison must still find it.
        self.run_main("--notes", "", actor="DevBot")

        self.assertEqual(self.last_row(actor="devbot"), "ses_test-01")

    def test_last_row_prints_none_when_nothing_matches(self) -> None:
        self.assertEqual(self.last_row(), "none")

    def test_last_row_does_not_treat_a_blank_actor_as_devbot(self) -> None:
        os.makedirs(os.path.dirname(self.csv_path), exist_ok=True)
        with open(self.csv_path, "w", newline="", encoding="utf-8") as fh:
            fh.write("session_id,datetime,project,notes,actor,skill:git-report\n")
            fh.write(f"ses_test-01,{NOW},{PROJECT},devbot row,devbot,4\n")
            fh.write(f"ses_test-02,{NOW},{PROJECT},unnamed row,,4\n")

        self.assertEqual(self.last_row(actor="devbot"), "ses_test-01")

    def test_last_row_treats_a_pre_actor_row_as_devbot(self) -> None:
        os.makedirs(os.path.dirname(self.csv_path), exist_ok=True)
        with open(self.csv_path, "w", newline="", encoding="utf-8") as fh:
            fh.write("session_id,datetime,project,notes,skill:git-report\n")
            fh.write(f"ses_test-01,{NOW},{PROJECT},legacy row,4\n")

        self.assertEqual(self.last_row(actor="devbot"), "ses_test-01")

    # ── the actor column ─────────────────────────────────────────────────────

    def test_actor_is_appended_to_the_base_columns(self) -> None:
        self.assertEqual(
            record_grades.BASE_COLUMNS,
            ["session_id", "datetime", "project", "notes", "actor"],
        )

    def test_actor_comes_from_the_flag(self) -> None:
        self.run_main("--notes", "", actor="scout")
        self.assertEqual(self.read_rows()[1][4], "scout")

    def test_actor_falls_back_to_the_env_var(self) -> None:
        with patch.dict(os.environ, {"DEV_BOT_AGENT_NAME": "developer"}):
            self.run_main("--notes", "", actor=None)
        self.assertEqual(self.read_rows()[1][4], "developer")

    def test_actor_flag_wins_over_the_env_var(self) -> None:
        with patch.dict(os.environ, {"DEV_BOT_AGENT_NAME": "developer"}):
            self.run_main("--notes", "", actor="reviewer")
        self.assertEqual(self.read_rows()[1][4], "reviewer")

    def test_actor_warns_and_uses_unknown_when_unset(self) -> None:
        stderr = io.StringIO()
        with patch.dict(os.environ, {}, clear=True), contextlib.redirect_stderr(stderr):
            self.run_main("--notes", "", actor=None)

        self.assertEqual(self.read_rows()[1][4], "unknown")
        self.assertIn("DEV_BOT_AGENT_NAME", stderr.getvalue())

    def test_blank_actor_never_reaches_the_csv(self) -> None:
        # A blank cell reads as "written before the column existed", so writing
        # one now would get the row backfilled and mislabelled later.
        with patch.dict(os.environ, {}, clear=True):
            self.run_main("--notes", "", actor="   ")
        self.assertEqual(self.read_rows()[1][4], "unknown")

    def test_blank_actor_falls_through_to_the_env_var(self) -> None:
        with patch.dict(os.environ, {"DEV_BOT_AGENT_NAME": "architect"}):
            self.run_main("--notes", "", actor="")
        self.assertEqual(self.read_rows()[1][4], "architect")

    def test_a_row_written_before_the_actor_column_is_backfilled_with_devbot(self) -> None:
        os.makedirs(os.path.dirname(self.csv_path), exist_ok=True)
        with open(self.csv_path, "w", newline="", encoding="utf-8") as fh:
            fh.write("session_id,datetime,project,notes,skill:git-report\n")
            fh.write(f"ses_old-01,{NOW},{PROJECT},legacy row,4\n")

        # A pre-column row cannot say who wrote it — and every one of them came
        # from the primary agent, so that is what it is stamped.
        self.run_main("--notes", "", actor="scout")

        rows = self.read_rows()
        self.assertEqual(rows[0][4], "actor")
        self.assertEqual(rows[1][4], "devbot")
        self.assertEqual(rows[2][4], "scout")

    def test_a_named_actor_is_never_rewritten(self) -> None:
        os.makedirs(os.path.dirname(self.csv_path), exist_ok=True)
        with open(self.csv_path, "w", newline="", encoding="utf-8") as fh:
            fh.write("session_id,datetime,project,notes,actor,skill:git-report\n")
            fh.write(f"ses_old-01,{NOW},{PROJECT},already named,devbot,4\n")

        self.run_main("--notes", "", actor="scout")

        self.assertEqual(self.read_rows()[1][4], "devbot")

    def test_a_blank_actor_on_a_matrix_that_has_the_column_is_left_blank(self) -> None:
        # The backfill is a one-time migration keyed on the header, not a rule
        # about empty cells. Once the column exists, a blank actor means "not
        # known" — stamping it devbot would mislabel whoever actually wrote it.
        os.makedirs(os.path.dirname(self.csv_path), exist_ok=True)
        with open(self.csv_path, "w", newline="", encoding="utf-8") as fh:
            fh.write("session_id,datetime,project,notes,actor,skill:git-report\n")
            fh.write(f"ses_old-01,{NOW},{PROJECT},unnamed row,,4\n")

        self.run_main("--notes", "", actor="scout")

        self.assertEqual(self.read_rows()[1][4], "")

    # ── the project column ───────────────────────────────────────────────────

    def test_project_name_is_the_project_parent_folder_and_folder(self) -> None:
        self.assertEqual(
            record_grades.project_name("/home/herberto/Development/Get-e/positioning-activities"),
            PROJECT,
        )

    def test_project_name_handles_a_single_segment_path(self) -> None:
        self.assertEqual(record_grades.project_name("/solo"), "solo")

    def test_project_root_defaults_to_the_current_directory(self) -> None:
        with patch("os.getcwd", return_value=self.project_root), contextlib.redirect_stdout(
            io.StringIO()
        ):
            record_grades.main(
                ["--devbot-root", self.root, "--now", NOW, "--session-id", "ses_cwd",
                 "--actor", "devbot", "--skill", "git-report=5"]
            )

        self.assertEqual(self.read_rows()[1][2], PROJECT)

    def test_explicit_project_root_wins_over_the_current_directory(self) -> None:
        with patch("os.getcwd", return_value="/somewhere/else/entirely"):
            self.run_main("--skill", "git-report=5")

        self.assertEqual(self.read_rows()[1][2], PROJECT)

    def test_rows_written_without_the_project_column_keep_an_empty_value(self) -> None:
        os.makedirs(os.path.dirname(self.csv_path), exist_ok=True)
        with open(self.csv_path, "w", newline="", encoding="utf-8") as fh:
            fh.write("session_id,datetime,notes,skill:git-report\nlegacy-01,2026-01-01 00:00:00,old,3\n")

        self.run_main("--skill", "git-report=5")

        header, legacy, fresh = self.read_rows()
        self.assertEqual(header[:4], ["session_id", "datetime", "project", "notes"])
        self.assertEqual(legacy[2], "")  # the script cannot invent a project
        self.assertEqual(fresh[2], PROJECT)

    # ── column union and canonical order ─────────────────────────────────────

    def test_new_tool_column_backfills_prior_rows_with_zero(self) -> None:
        self.run_main("--skill", "git-report=5")
        self.run_main("--notes", "graphify: marginal here", "--mcp", "graphify=1")

        header, first, second = self.read_rows()
        self.assertEqual(
            header,
            ["session_id", "datetime", "project", "notes", "actor", "mcp:graphify", "skill:git-report"],
        )
        self.assertEqual(first[5:], ["0", "5"])  # graphify column backfilled
        self.assertEqual(second[5:], ["1", "0"])  # git-report untouched by the new row

    def test_columns_are_regrouped_mcp_before_skill(self) -> None:
        # Skill arrives first; MCP must still be ordered before it.
        self.run_main(
            "--notes", "remember-session: redundant here",
            "--skill", "remember-session=2",
        )
        self.run_main(
            "--notes", "codebase-memory: grep substituted",
            "--mcp", "codebase-memory=3",
        )

        header = self.read_rows()[0]
        self.assertEqual(
            header,
            [
                "session_id",
                "datetime",
                "project",
                "notes",
                "actor",
                "mcp:codebase-memory",
                "skill:remember-session",
            ],
        )

    def test_devbot_tools_get_one_column_per_tool(self) -> None:
        self.run_main(
            "--notes", "git-report: marginal here",
            "--mcp-tool", "search-memories=5",
            "--mcp-tool", "git-report=1",
        )

        header = self.read_rows()[0]
        self.assertEqual(
            header,
            [
                "session_id",
                "datetime",
                "project",
                "notes",
                "actor",
                "mcp:devbot-tools:git-report",
                "mcp:devbot-tools:search-memories",
            ],
        )

    def test_unused_tool_without_a_column_is_not_materialised(self) -> None:
        self.run_main("--mcp", "graphify=0")

        header = self.read_rows()[0]
        self.assertEqual(header, ["session_id", "datetime", "project", "notes", "actor"])

    # ── notes: quoting and line breaks ───────────────────────────────────────

    def test_notes_with_separators_round_trip(self) -> None:
        note = 'grade 3: a "substitute", e.g. codebase-memory'
        self.run_main("--notes", note)

        self.assertEqual(self.read_rows()[1][3], note)

    def test_notes_keep_their_line_breaks(self) -> None:
        self.run_main("--notes", "line one\nline two\nline three")

        self.assertEqual(self.read_rows()[1][3], "line one\nline two\nline three")

    def test_notes_line_breaks_survive_a_second_append(self) -> None:
        self.run_main("--notes", "first\nsecond")
        self.run_main("--notes", "third")

        rows = self.read_rows()
        self.assertEqual(rows[1][3], "first\nsecond")
        self.assertEqual(rows[2][3], "third")

    def test_notes_trailing_whitespace_and_blank_edges_are_trimmed(self) -> None:
        self.run_main("--notes", "\nline one   \nline two\t\n\n")

        self.assertEqual(self.read_rows()[1][3], "line one\nline two")

    def test_notes_carriage_returns_are_normalised_to_line_feeds(self) -> None:
        self.run_main("--notes", "line one\r\nline two\rline three")

        self.assertEqual(self.read_rows()[1][3], "line one\nline two\nline three")

    def test_empty_notes_are_allowed(self) -> None:
        self.run_main()

        self.assertEqual(self.read_rows()[1][3], "")

    # ── a 1-3 grade must be explained in the notes ───────────────────────────

    def test_grade_1_without_naming_the_tool_is_rejected(self) -> None:
        stderr = io.StringIO()
        with self.assertRaises(SystemExit) as ctx, contextlib.redirect_stderr(stderr):
            self.run_main("--notes", "nothing to say", "--mcp", "graphify=1")

        self.assertEqual(ctx.exception.code, 2)
        self.assertIn("graphify", stderr.getvalue())

    def test_grade_2_without_naming_the_tool_is_rejected(self) -> None:
        with self.assertRaises(SystemExit) as ctx:
            self.run_main("--notes", "nothing to say", "--skill", "git-report=2")
        self.assertEqual(ctx.exception.code, 2)

    def test_grade_3_without_naming_the_tool_is_rejected(self) -> None:
        with self.assertRaises(SystemExit) as ctx:
            self.run_main("--notes", "nothing to say", "--skill", "git-report=3")
        self.assertEqual(ctx.exception.code, 2)

    def test_every_1_3_grade_in_a_multi_tool_row_must_be_named(self) -> None:
        with self.assertRaises(SystemExit) as ctx:
            self.run_main(
                "--notes", "graphify: marginal here",
                "--mcp", "graphify=2",
                "--skill", "git-report=3",
            )
        self.assertEqual(ctx.exception.code, 2)

    def test_naming_the_short_name_of_a_devbot_tool_is_enough(self) -> None:
        self.run_main(
            "--notes", "format-md: prettier unavailable in the container",
            "--mcp-tool", "format-md=2",
        )

        self.assertEqual(self.read_rows()[1][5], "2")

    def test_naming_a_namespaced_skill_by_its_last_segment_is_enough(self) -> None:
        self.run_main(
            "--notes", "makefile: raw docker exec substituted",
            "--skill", "devbot:makefile=3",
        )

        self.assertEqual(self.read_rows()[1][5], "3")

    def test_grade_explanation_matching_is_case_insensitive(self) -> None:
        self.run_main("--notes", "Graphify: marginal here", "--mcp", "graphify=2")

        self.assertEqual(self.read_rows()[1][5], "2")

    def test_grades_0_4_and_5_need_no_explanation(self) -> None:
        self.run_main(
            "--notes", "",
            "--mcp", "graphify=0",
            "--mcp", "codebase-memory=4",
            "--skill", "git-report=5",
        )

        self.assertEqual(self.read_rows()[1][3], "")

    # ── file permissions ─────────────────────────────────────────────────────

    def test_new_csv_permissions_follow_umask_not_mkstemp(self) -> None:
        self.run_main("--notes", "git-report: marginal", "--skill", "git-report=1")

        umask = os.umask(0)
        os.umask(umask)
        mode = stat.S_IMODE(os.stat(self.csv_path).st_mode)
        self.assertEqual(mode, 0o644 & ~umask)

    def test_existing_file_permissions_are_preserved(self) -> None:
        os.makedirs(os.path.dirname(self.csv_path), exist_ok=True)
        with open(self.csv_path, "w", encoding="utf-8") as fh:
            fh.write("session_id,datetime,notes\n")
        os.chmod(self.csv_path, 0o640)

        self.run_main("--notes", "git-report: marginal", "--skill", "git-report=1")

        self.assertEqual(stat.S_IMODE(os.stat(self.csv_path).st_mode), 0o640)

    # ── validation ───────────────────────────────────────────────────────────

    def test_out_of_range_grade_is_rejected(self) -> None:
        with self.assertRaises(SystemExit) as ctx:
            self.run_main("--skill", "git-report=6")
        self.assertEqual(ctx.exception.code, 2)

    def test_non_integer_grade_is_rejected(self) -> None:
        with self.assertRaises(SystemExit) as ctx:
            self.run_main("--skill", "git-report=high")
        self.assertEqual(ctx.exception.code, 2)

    def test_malformed_pair_is_rejected(self) -> None:
        with self.assertRaises(SystemExit) as ctx:
            self.run_main("--skill", "git-report")
        self.assertEqual(ctx.exception.code, 2)

    def test_grading_devbot_tools_as_a_server_is_rejected(self) -> None:
        with self.assertRaises(SystemExit) as ctx:
            self.run_main("--mcp", "devbot-tools=5")
        self.assertEqual(ctx.exception.code, 2)

    def test_duplicate_tool_is_rejected(self) -> None:
        with self.assertRaises(SystemExit) as ctx:
            self.run_main("--skill", "git-report=1", "--skill", "git-report=2")
        self.assertEqual(ctx.exception.code, 2)

    # ── devbot root resolution ───────────────────────────────────────────────

    def test_explicit_root_wins_over_the_environment(self) -> None:
        resolved = record_grades.resolve_devbot_root(
            "/explicit/root", {"DEV_BOT_ROOT": "/env/root"}, _MODULE_PATH
        )

        self.assertEqual(resolved, "/explicit/root")

    def test_environment_root_is_used_when_no_flag_is_given(self) -> None:
        resolved = record_grades.resolve_devbot_root(
            None, {"DEV_BOT_ROOT": "/env/root"}, _MODULE_PATH
        )

        self.assertEqual(resolved, "/env/root")

    def test_blank_environment_root_falls_through_to_the_walk_up(self) -> None:
        with tempfile.TemporaryDirectory() as install:
            os.makedirs(os.path.join(install, "src", "agentic", "self-improvement"))
            script = os.path.join(install, "src", "agentic", "self-improvement", "record-grades.py")

            resolved = record_grades.resolve_devbot_root(
                None, {"DEV_BOT_ROOT": "   "}, Path(script)
            )

            # realpath both sides: the walk-up resolves the script path, and a
            # temp dir can itself sit behind a symlink (macOS /tmp).
            self.assertEqual(os.path.realpath(resolved), os.path.realpath(install))

    def test_walk_up_from_the_script_location_finds_the_install_root(self) -> None:
        with tempfile.TemporaryDirectory() as install:
            os.makedirs(os.path.join(install, "src", "agentic"))
            script = os.path.join(install, "src", "agentic", "skills", "grade-tools", "record-grades.py")

            resolved = record_grades.resolve_devbot_root(None, {}, Path(script))

            self.assertEqual(os.path.realpath(resolved), os.path.realpath(install))

    def test_unresolvable_root_is_a_fatal_error(self) -> None:
        with tempfile.TemporaryDirectory() as nowhere:
            stderr = io.StringIO()
            with self.assertRaises(SystemExit) as ctx, contextlib.redirect_stderr(stderr):
                record_grades.resolve_devbot_root(
                    None, {}, Path(nowhere) / "src" / "record-grades.py"
                )

            self.assertEqual(ctx.exception.code, 3)
            self.assertIn("DEV_BOT_ROOT", stderr.getvalue())

    # ── session id resolution ────────────────────────────────────────────────

    def test_explicit_session_id_wins(self) -> None:
        with patch.dict(os.environ, {"DEV_BOT_SESSION_ID": "ses_env"}):
            self.assertEqual(record_grades.resolve_session_id("ses_explicit"), "ses_explicit")

    def test_env_session_id_is_used(self) -> None:
        with patch.dict(os.environ, {"DEV_BOT_SESSION_ID": "ses_env"}):
            self.assertEqual(record_grades.resolve_session_id(None), "ses_env")

    def test_missing_session_id_falls_back_with_a_warning(self) -> None:
        env = {k: v for k, v in os.environ.items() if k != "DEV_BOT_SESSION_ID"}
        stderr = io.StringIO()
        with patch.dict(os.environ, env, clear=True), contextlib.redirect_stderr(stderr):
            resolved = record_grades.resolve_session_id(None)

        self.assertEqual(resolved, "unknown")
        self.assertIn("WARN:", stderr.getvalue())

    # ── the shared CSV contract ──────────────────────────────────────────────

    def test_the_reader_agrees_on_the_csv_contract(self) -> None:
        # tool_grades.py holds its own copy of the column order and the timestamp
        # format, kept in sync by a source comment alone. A drift between the two
        # would silently mis-read the matrix, so compare them instead of trusting
        # the comment.
        self.assertEqual(list(tool_grades_shared.BASE_COLUMNS), record_grades.BASE_COLUMNS)
        self.assertEqual(tool_grades_shared.DATETIME_FORMAT, record_grades.DATETIME_FORMAT)


class AgentGradesTest(unittest.TestCase):
    """The long-format delegation record: one row per delegation."""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = self._tmp.name
        self.project_root = os.path.join(self.root, "Get-e", "positioning-activities")
        os.makedirs(self.project_root, exist_ok=True)
        self.db = os.path.join(self.root, "opencode.db")
        self.agent_csv = os.path.join(self.root, ".agents", "logs", "agent-delegations.csv")
        self.environ = {
            "DEV_BOT_HARNESS": "opencode-v2",
            "OPENCODE_DB_PATH": self.db,
            "DEV_BOT_ROOT": self.root,
        }

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def seed(self, rows: list[tuple]) -> None:
        connection = sqlite3.connect(self.db)
        connection.execute(
            "create table session_v2 (id text primary key, parent_id text, agent text,"
            " time_created integer, time_updated integer, time_idle integer,"
            " version text default '2.1.0')"
        )
        connection.executemany(
            "insert into session_v2"
            " (id, parent_id, agent, time_created, time_updated, time_idle)"
            " values (?, ?, ?, ?, ?, ?)",
            rows,
        )
        connection.commit()
        connection.close()

    def run_grade(self, *args: str, session: str = "ses_test", actor: str = "devbot") -> int:
        argv = [
            "--devbot-root", self.root,
            "--project-root", self.project_root,
            "--now", NOW,
            "--session-id", session,
            "--actor", actor,
            *args,
        ]
        self.stderr = io.StringIO()
        # clear=True: the dict is the whole environment. Merged, a test that
        # pops DEV_BOT_HARNESS from it still sees the ambient value the harness
        # running the suite exported, and asserts on a state it never built.
        with patch.dict(os.environ, self.environ, clear=True):
            with contextlib.redirect_stdout(io.StringIO()):
                with contextlib.redirect_stderr(self.stderr):
                    return record_grades.main(argv)

    def agent_rows(self) -> list[dict]:
        with open(self.agent_csv, newline="", encoding="utf-8") as fh:
            return list(csv.DictReader(fh))

    def test_one_row_per_delegation_with_its_duration(self) -> None:
        self.seed([("ses_a", "ses_test", "scout", 1000, 5000, 151000)])
        self.assertEqual(self.run_grade("--agent", "scout=5"), 0)
        row = self.agent_rows()[0]
        self.assertEqual(row["agent"], "scout")
        self.assertEqual(row["grade"], "5")
        self.assertEqual(row["duration_s"], "150")
        self.assertEqual(row["delegating_actor"], "devbot")
        self.assertEqual(row["project"], PROJECT)

    def test_the_same_agent_graded_twice_takes_two_delegations(self) -> None:
        self.seed([
            ("ses_a", "ses_test", "reviewer", 1000, 2000, 61000),
            ("ses_b", "ses_test", "reviewer", 100000, 101000, 162000),
        ])
        self.assertEqual(self.run_grade("--agent", "reviewer=4", "--agent", "reviewer=2",
                                        "--notes", "reviewer: the second run repeated itself"), 0)
        self.assertEqual([row["duration_s"] for row in self.agent_rows()], ["60", "62"])

    def test_a_delegation_already_graded_is_not_reused(self) -> None:
        self.seed([
            ("ses_a", "ses_test", "scout", 1000, 2000, 61000),
            ("ses_b", "ses_test", "scout", 100000, 101000, 162000),
        ])
        self.run_grade("--agent", "scout=4")
        self.run_grade("--agent", "scout=5")
        self.assertEqual([row["duration_s"] for row in self.agent_rows()], ["60", "62"])

    def test_a_running_delegation_records_its_last_update(self) -> None:
        self.seed([("ses_a", "ses_test", "reviewer", 0, 42000, None)])
        self.run_grade("--agent", "reviewer=4")
        self.assertEqual(self.agent_rows()[0]["duration_s"], "42")

    def test_a_grade_without_a_matching_delegation_keeps_the_row(self) -> None:
        self.assertEqual(self.run_grade("--agent", "scout=3",
                                        "--notes", "scout: no record found for it"), 0)
        row = self.agent_rows()[0]
        self.assertEqual(row["duration_s"], "")
        self.assertEqual(row["started"], "")

    def test_builtin_subagents_are_refused(self) -> None:
        with self.assertRaises(SystemExit) as caught:
            self.run_grade("--agent", "explore=5")
        self.assertEqual(caught.exception.code, 2)
        self.assertFalse(os.path.exists(self.agent_csv))

    def test_a_1_3_grade_must_name_the_subagent(self) -> None:
        self.seed([("ses_a", "ses_test", "scout", 1000, 2000, 3000)])
        with self.assertRaises(SystemExit) as caught:
            self.run_grade("--agent", "scout=2", "--notes", "nothing named here")
        self.assertEqual(caught.exception.code, 2)

    def test_the_devteam_prefix_is_normalised(self) -> None:
        self.seed([("ses_a", "ses_test", "devteam/reviewer", 1000, 2000, 3000)])
        self.assertEqual(self.run_grade("--agent", "devteam/reviewer=4"), 0)
        self.assertEqual(self.agent_rows()[0]["agent"], "reviewer")

    def test_the_harness_is_read_from_config_without_the_variable(self) -> None:
        # The launcher is the only exporter of DEV_BOT_HARNESS, so a harness
        # process started another way used to lose every duration, silently.
        self.seed([("ses_a", "ses_test", "scout", 1000, 5000, 151000)])
        with open(os.path.join(self.project_root, ".devbot.project.jsonc"), "w",
                  encoding="utf-8") as handle:
            handle.write('{"harness": "opencode-v2"}\n')
        self.environ.pop("DEV_BOT_HARNESS")
        self.assertEqual(self.run_grade("--agent", "scout=5"), 0)
        self.assertEqual(self.agent_rows()[0]["duration_s"], "150")

    def test_an_unresolvable_harness_warns_instead_of_going_quiet(self) -> None:
        self.seed([("ses_a", "ses_test", "scout", 1000, 5000, 151000)])
        self.environ.pop("DEV_BOT_HARNESS")
        self.assertEqual(self.run_grade("--agent", "scout=5"), 0)
        self.assertIn("DEV_BOT_HARNESS is unset", self.stderr.getvalue())
        self.assertEqual(self.agent_rows()[0]["duration_s"], "")

    def test_an_unsupported_harness_says_so_rather_than_blaming_the_environment(self) -> None:
        # opencode-v1 is a real harness with no reader. Reporting it as "unset"
        # sends the operator to check a variable that is already set; reporting
        # it under another name describes a value that was never configured.
        self.seed([("ses_a", "ses_test", "scout", 1000, 5000, 151000)])
        self.environ["DEV_BOT_HARNESS"] = "opencode"
        self.assertEqual(self.run_grade("--agent", "scout=5"), 0)
        message = self.stderr.getvalue()
        self.assertIn("the configured harness 'opencode'", message)
        self.assertIn("no backend for", message)
        self.assertNotIn("DEV_BOT_HARNESS is unset", message)
        self.assertEqual(self.agent_rows()[0]["duration_s"], "")

    def test_a_zero_grade_is_refused(self) -> None:
        # 0 means "not delegated to"; writing it would consume a delegation that
        # a real grade still needs, and shift every later pairing.
        self.seed([("ses_a", "ses_test", "scout", 1000, 5000, 151000)])
        with self.assertRaises(SystemExit) as caught:
            self.run_grade("--agent", "scout=0")
        self.assertEqual(caught.exception.code, 2)
        self.assertFalse(os.path.exists(self.agent_csv))

    def test_a_self_grade_is_refused(self) -> None:
        # The skill forbids it; the script must too, or a subagent can simply
        # invoke the recorder itself and write the one opinion the record excludes.
        self.seed([("ses_a", "ses_test", "reviewer", 1000, 5000, 151000)])
        with self.assertRaises(SystemExit) as caught:
            self.run_grade("--agent", "reviewer=5", actor="reviewer")
        self.assertEqual(caught.exception.code, 2)
        self.assertFalse(os.path.exists(self.agent_csv))

    def test_a_low_grade_cannot_borrow_a_later_high_grade(self) -> None:
        # Every occurrence is validated: collapsing them into one dict let the
        # 5 excuse the 2 that has no explanation.
        self.seed([("ses_a", "ses_test", "reviewer", 1000, 2000, 3000)])
        with self.assertRaises(SystemExit) as caught:
            self.run_grade("--agent", "reviewer=2", "--agent", "reviewer=5")
        self.assertEqual(caught.exception.code, 2)

    def test_each_row_carries_its_own_delegation_id(self) -> None:
        # The identity is the harness's id, not the start second: two children
        # can start inside one second and one grade would consume both.
        self.seed([
            ("ses_a", "ses_test", "reviewer", 1000, 2000, 61000),
            ("ses_b", "ses_test", "reviewer", 1000, 2000, 61000),
        ])
        self.assertEqual(self.run_grade("--agent", "reviewer=4", "--agent", "reviewer=4"), 0)
        rows = self.agent_rows()
        self.assertEqual([row["delegation_id"] for row in rows], ["ses_a", "ses_b"])

    def test_two_concurrent_runs_never_share_a_delegation(self) -> None:
        # Pairing outside the append's lock let both runs see the same
        # delegation as ungraded and write it twice.
        self.seed([
            ("ses_a", "ses_test", "scout", 1000, 2000, 61000),
            ("ses_b", "ses_test", "scout", 50000, 51000, 111000),
        ])
        argv = [
            "python3", str(_MODULE_PATH),
            "--devbot-root", self.root,
            "--project-root", self.project_root,
            "--now", NOW,
            "--session-id", "ses_test",
            "--actor", "devbot",
            "--notes", "scout: fine",
            "--agent", "scout=4",
            "--silent",
        ]
        environment = {**os.environ, **self.environ}
        runs = [
            subprocess.Popen(argv, env=environment,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            for _ in range(2)
        ]
        for run in runs:
            self.assertEqual(run.wait(), 0)
        rows = self.agent_rows()
        self.assertEqual(len(rows), 2)
        self.assertEqual(
            sorted(row["delegation_id"] for row in rows), ["ses_a", "ses_b"]
        )

    def test_a_foreign_record_aborts_before_the_matrix_row_is_written(self) -> None:
        # The matrix row goes first; a record this run cannot append to must not
        # leave a row beside it that looks like a finished grade.
        self.seed([("ses_a", "ses_test", "scout", 1000, 5000, 151000)])
        os.makedirs(os.path.dirname(self.agent_csv), exist_ok=True)
        with open(self.agent_csv, "w", newline="", encoding="utf-8") as handle:
            handle.write("session_id,notes\nx,y\n")
        with self.assertRaises(SystemExit) as caught:
            self.run_grade("--skill", "git-report=5", "--agent", "scout=4")
        self.assertEqual(caught.exception.code, 3)
        tools_csv = os.path.join(self.root, ".agents", "logs", "tools-grades.csv")
        self.assertFalse(os.path.exists(tools_csv))

    def test_an_explicit_id_pairs_that_delegation_not_the_first(self) -> None:
        # A delegator grades from finished reports, so its order is completion
        # order; without the id the grade would attach to the earlier run.
        self.seed([
            ("ses_a", "ses_test", "scout", 1000, 2000, 61000),
            ("ses_b", "ses_test", "scout", 90000, 91000, 151000),
        ])
        self.assertEqual(self.run_grade("--agent", "scout=2@ses_b",
                                        "--notes", "scout: the second run repeated itself"), 0)
        row = self.agent_rows()[0]
        self.assertEqual(row["delegation_id"], "ses_b")
        self.assertEqual(row["duration_s"], "61")

    def test_an_unknown_delegation_id_is_refused_before_anything_is_written(self) -> None:
        self.seed([("ses_a", "ses_test", "scout", 1000, 2000, 61000)])
        with self.assertRaises(SystemExit) as caught:
            self.run_grade("--skill", "git-report=5", "--agent", "scout=4@ses_nope")
        self.assertEqual(caught.exception.code, 2)
        self.assertFalse(os.path.exists(self.agent_csv))
        self.assertFalse(
            os.path.exists(os.path.join(self.root, ".agents", "logs", "tools-grades.csv"))
        )

    def test_the_same_delegation_id_twice_is_refused(self) -> None:
        # The second occurrence fell through to "nothing left to pair" and wrote
        # a detached row; one delegation must not be graded twice.
        self.seed([("ses_a", "ses_test", "scout", 1000, 2000, 61000)])
        with self.assertRaises(SystemExit) as caught:
            self.run_grade("--skill", "git-report=5",
                           "--agent", "scout=4@ses_a", "--agent", "scout=5@ses_a")
        self.assertEqual(caught.exception.code, 2)
        self.assertFalse(os.path.exists(self.agent_csv))

    def test_a_retry_after_a_lost_matrix_row_converges(self) -> None:
        # The half-finished state: the delegation row landed, the matrix row did
        # not. Refusing the retry would leave it unrecoverable forever.
        self.seed([("ses_a", "ses_test", "scout", 1000, 2000, 61000)])
        self.assertEqual(self.run_grade("--agent", "scout=4@ses_a"), 0)
        os.unlink(os.path.join(self.root, ".agents", "logs", "tools-grades.csv"))
        self.assertEqual(self.run_grade("--agent", "scout=4@ses_a"), 0)
        self.assertEqual(len(self.agent_rows()), 1)
        self.assertTrue(
            os.path.exists(os.path.join(self.root, ".agents", "logs", "tools-grades.csv"))
        )

    def test_the_same_run_regraded_differently_is_a_conflict(self) -> None:
        self.seed([("ses_a", "ses_test", "scout", 1000, 2000, 61000)])
        self.assertEqual(self.run_grade("--agent", "scout=4@ses_a"), 0)
        with self.assertRaises(SystemExit) as caught:
            self.run_grade("--agent", "scout=5@ses_a")
        self.assertEqual(caught.exception.code, 2)

    def test_two_concurrent_runs_of_one_explicit_id_leave_one_row_each(self) -> None:
        # Both used to pass an unlocked preflight, and the loser then failed on
        # the delegation write after its matrix row was already committed.
        self.seed([("ses_a", "ses_test", "scout", 1000, 2000, 61000)])
        argv = [
            "python3", str(_MODULE_PATH),
            "--devbot-root", self.root,
            "--project-root", self.project_root,
            "--now", NOW,
            "--session-id", "ses_test",
            "--actor", "devbot",
            "--notes", "scout: fine",
            "--agent", "scout=4@ses_a",
            "--silent",
        ]
        environment = {**os.environ, **self.environ}
        runs = [
            subprocess.Popen(argv, env=environment,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            for _ in range(2)
        ]
        self.assertEqual(sorted(run.wait() for run in runs), [0, 0])
        # One delegation record, however many times it is graded identically.
        self.assertEqual(len(self.agent_rows()), 1)
        tools_csv = os.path.join(self.root, ".agents", "logs", "tools-grades.csv")
        with open(tools_csv, newline="", encoding="utf-8") as handle:
            # Header plus one matrix row per run: each run is its own slice.
            self.assertEqual(len(list(csv.reader(handle))), 3)

    def test_no_agent_flag_writes_no_delegation_file(self) -> None:
        self.assertEqual(self.run_grade("--skill", "git-report=5"), 0)
        self.assertFalse(os.path.exists(self.agent_csv))

    def test_the_tool_matrix_is_untouched(self) -> None:
        self.seed([("ses_a", "ses_test", "scout", 1000, 2000, 3000)])
        self.run_grade("--agent", "scout=4")
        tools_csv = os.path.join(self.root, ".agents", "logs", "tools-grades.csv")
        with open(tools_csv, newline="", encoding="utf-8") as fh:
            header = next(csv.reader(fh))
        self.assertNotIn("agent:scout", header)


if __name__ == "__main__":
    unittest.main()
