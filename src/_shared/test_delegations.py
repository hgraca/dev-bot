#!/usr/bin/env python3
"""Tests for delegations.py — the per-delegation duration reader."""

from __future__ import annotations

import glob
import json
import os
import sqlite3
import sys
import tempfile
import unittest
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import delegations as dg  # noqa: E402

OPENCODE_V2_DIR = os.path.join(HERE, "..", "harnesses", "opencode-v2")


def build_session_db(path, rows, versions=None):
    connection = sqlite3.connect(path)
    connection.execute(
        "create table session_v2 ("
        " id text primary key, parent_id text, agent text,"
        " time_created integer, time_updated integer, time_idle integer,"
        " version text default '2.1.0')"
    )
    connection.executemany(
        "insert into session_v2 (id, parent_id, agent, time_created, time_updated, time_idle)"
        " values (?, ?, ?, ?, ?, ?)",
        rows,
    )
    for session_id, version in (versions or {}).items():
        connection.execute(
            "update session_v2 set version = ? where id = ?", (version, session_id)
        )
    connection.commit()
    connection.close()


def transcript_line(entry):
    return json.dumps(entry) + "\n"


class NormaliseTest(unittest.TestCase):
    def test_folds_the_devteam_prefix(self):
        self.assertEqual(dg.normalise_agent("devteam/reviewer"), "reviewer")

    def test_lowercases_and_trims(self):
        self.assertEqual(dg.normalise_agent("  Reviewer "), "reviewer")

    def test_empty_is_empty(self):
        self.assertEqual(dg.normalise_agent(None), "")

    def test_first_party_excludes_harness_builtins(self):
        self.assertTrue(dg.first_party("devteam/scout"))
        self.assertFalse(dg.first_party("explore"))
        self.assertFalse(dg.first_party("general"))


class OpencodeV2Test(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.db = os.path.join(self.tmp.name, "opencode.db")

    def read(self, rows, session="ses_parent", versions=None):
        build_session_db(self.db, rows, versions)
        return dg.for_session(session, dg.OPENCODE_V2, {dg.OPENCODE_DB_ENV: self.db})

    def test_a_migrated_1x_child_is_not_a_delegation(self):
        # session_v2 also holds migrated 1.x rows; timing one would shift every
        # positional pairing after it.
        found = self.read(
            [("ses_a", "ses_parent", "scout", 1000, 5000, 151000)],
            versions={"ses_a": "1.9.0"},
        )
        self.assertEqual(found, [])

    def test_a_source_build_child_is_a_delegation(self):
        found = self.read(
            [("ses_a", "ses_parent", "scout", 1000, 5000, 151000)],
            versions={"ses_a": "0.0.0--20261208"},
        )
        self.assertEqual([entry["id"] for entry in found], ["ses_a"])

    def test_duration_is_idle_minus_created(self):
        found = self.read([("ses_a", "ses_parent", "scout", 1000, 5000, 151000)])
        self.assertEqual(found, [
            {"id": "ses_a", "agent": "scout", "duration_s": 150,
             "started": found[0]["started"]},
        ])

    def test_running_delegation_falls_back_to_the_last_update(self):
        found = self.read([("ses_a", "ses_parent", "reviewer", 0, 42000, None)])
        self.assertEqual(found[0]["duration_s"], 42)

    def test_a_tie_on_start_time_orders_by_id(self):
        # Two parallel children can share a millisecond; without a tie-breaker
        # the order is whatever the engine returns, and grades are positional.
        found = self.read([
            ("ses_z", "ses_parent", "scout", 1000, 2000, 3000),
            ("ses_a", "ses_parent", "scout", 1000, 2000, 3000),
        ])
        self.assertEqual([entry["id"] for entry in found], ["ses_a", "ses_z"])

    def test_orders_by_creation(self):
        found = self.read([
            ("ses_b", "ses_parent", "critic", 9000, 10000, 11000),
            ("ses_a", "ses_parent", "scout", 1000, 2000, 3000),
        ])
        self.assertEqual([entry["agent"] for entry in found], ["scout", "critic"])

    def test_ignores_another_sessions_children(self):
        found = self.read([("ses_a", "ses_other", "scout", 0, 1000, 2000)])
        self.assertEqual(found, [])

    def test_drops_harness_builtins(self):
        found = self.read([
            ("ses_a", "ses_parent", "explore", 0, 1000, 2000),
            ("ses_b", "ses_parent", "general", 0, 1000, 2000),
            ("ses_c", "ses_parent", "scout", 0, 1000, 2000),
        ])
        self.assertEqual([entry["agent"] for entry in found], ["scout"])

    def test_missing_database_is_not_an_error(self):
        environ = {dg.OPENCODE_DB_ENV: "/no/such.db"}
        self.assertEqual(dg.for_session("ses_parent", dg.OPENCODE_V2, environ), [])

    def test_unreadable_schema_is_not_an_error(self):
        sqlite3.connect(self.db).execute("create table unrelated (id text)").connection.commit()
        environ = {dg.OPENCODE_DB_ENV: self.db}
        self.assertEqual(dg.for_session("ses_parent", dg.OPENCODE_V2, environ), [])


class ClaudecodeTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        project = os.path.join(self.tmp.name, "slug")
        os.makedirs(project)
        self.transcript = os.path.join(project, "ses_abc.jsonl")
        self.environ = {dg.CLAUDE_PROJECTS_ENV: self.tmp.name}

    def write(self, entries):
        with open(self.transcript, "w", encoding="utf-8") as handle:
            handle.writelines(transcript_line(entry) for entry in entries)

    def task_use(self, call, agent, stamp):
        return {"type": "assistant", "timestamp": stamp, "message": {"content": [
            {"type": "tool_use", "id": call, "name": "Task",
             "input": {"subagent_type": agent, "prompt": "x"}},
        ]}}

    def task_result(self, call, stamp):
        return {"type": "user", "timestamp": stamp, "message": {"content": [
            {"type": "tool_result", "tool_use_id": call, "content": "done"},
        ]}}

    def test_pairs_task_use_with_its_result(self):
        self.write([
            self.task_use("t1", "scout", "2026-12-08T10:00:00Z"),
            self.task_result("t1", "2026-12-08T10:02:30Z"),
        ])
        found = dg._from_claudecode("ses_abc", self.environ)
        self.assertEqual(found, [
            {"id": "t1", "agent": "scout", "duration_s": 150,
             "started": found[0]["started"]},
        ])

    def test_ignores_other_tools(self):
        self.write([
            {"type": "assistant", "timestamp": "2026-12-08T10:00:00Z", "message": {"content": [
                {"type": "tool_use", "id": "b1", "name": "Bash", "input": {}},
            ]}},
            self.task_result("b1", "2026-12-08T10:05:00Z"),
        ])
        self.assertEqual(dg._from_claudecode("ses_abc", self.environ), [])

    def test_drops_an_unreturned_delegation(self):
        self.write([self.task_use("t1", "scout", "2026-12-08T10:00:00Z")])
        self.assertEqual(dg._from_claudecode("ses_abc", self.environ), [])

    def test_drops_builtins(self):
        self.write([
            self.task_use("t1", "explore", "2026-12-08T10:00:00Z"),
            self.task_result("t1", "2026-12-08T10:01:00Z"),
        ])
        self.assertEqual(dg.for_session("ses_abc", dg.CLAUDECODE, self.environ), [])

    def test_orders_by_start_not_by_completion(self):
        # Two delegations in flight at once: the earlier-starting one finishes
        # last, and the grade must still pair with the earlier start.
        self.write([
            self.task_use("t1", "scout", "2026-12-08T10:00:00Z"),
            self.task_use("t2", "critic", "2026-12-08T10:01:00Z"),
            self.task_result("t2", "2026-12-08T10:02:00Z"),
            self.task_result("t1", "2026-12-08T10:05:00Z"),
        ])
        found = dg._from_claudecode("ses_abc", self.environ)
        self.assertEqual([entry["agent"] for entry in found], ["scout", "critic"])

    def test_missing_transcript_is_not_an_error(self):
        self.assertEqual(dg._from_claudecode("ses_missing", self.environ), [])

    def test_a_path_shaped_id_never_matches_a_glob(self):
        self.assertIsNone(dg._claudecode_transcript("../etc/passwd", self.environ))


class HarnessResolutionTest(unittest.TestCase):
    """`DEV_BOT_HARNESS` is exported by start.sh alone — config is the fallback."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.project = self.tmp.name
        self.install = os.path.join(self.tmp.name, "install")
        os.makedirs(self.install)
        self.environ = {"DEV_BOT_ROOT": self.install}

    def write(self, path, text):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(text)

    def test_the_environment_wins(self):
        self.write(os.path.join(self.project, dg.PROJECT_CONFIG), '{"harness": "claudecode"}')
        self.assertEqual(
            dg.resolve_harness({**self.environ, dg.HARNESS_ENV: "opencode-v2"}, self.project),
            "opencode-v2",
        )

    def test_the_project_config_answers_when_the_variable_is_absent(self):
        self.write(os.path.join(self.project, dg.PROJECT_CONFIG), '{"harness": "opencode-v2"}')
        self.assertEqual(dg.resolve_harness(self.environ, self.project), "opencode-v2")

    def test_the_global_config_is_the_last_resort(self):
        self.write(os.path.join(self.install, dg.GLOBAL_CONFIG), '{"harness": "claudecode"}')
        self.assertEqual(dg.resolve_harness(self.environ, self.project), "claudecode")

    def test_a_jsonc_comment_does_not_hide_the_key(self):
        self.write(
            os.path.join(self.project, dg.PROJECT_CONFIG),
            '{\n  // the launcher writes this\n  "harness": "opencode-v2",\n}\n',
        )
        self.assertEqual(dg.resolve_harness(self.environ, self.project), "opencode-v2")

    def test_an_unsupported_harness_resolves_to_nothing(self):
        # opencode-v1 has no backend: reporting it as resolved would suppress
        # the warning while every duration came out blank.
        self.write(os.path.join(self.project, dg.PROJECT_CONFIG), '{"harness": "opencode"}')
        self.assertEqual(dg.resolve_harness(self.environ, self.project), "")
        self.assertEqual(
            dg.resolve_harness({dg.HARNESS_ENV: "opencode"}, self.project), ""
        )

    def test_the_configured_name_is_available_even_when_unreadable(self):
        # The caller warns differently for "named but unreadable" than for
        # "nothing named"; it needs the raw name to tell them apart.
        self.assertEqual(
            dg.configured_harness({dg.HARNESS_ENV: "opencode"}, self.project), "opencode"
        )
        self.assertEqual(dg.resolve_harness({dg.HARNESS_ENV: "opencode"}, self.project), "")

    def test_an_unknown_value_is_ignored(self):
        self.write(os.path.join(self.project, dg.PROJECT_CONFIG), '{"harness": "vim"}')
        self.assertEqual(dg.resolve_harness(self.environ, self.project), "")

    def test_no_config_at_all_resolves_to_nothing(self):
        self.assertEqual(dg.resolve_harness(self.environ, self.project), "")

    def test_a_malformed_config_is_not_an_error(self):
        self.write(os.path.join(self.project, dg.PROJECT_CONFIG), "{not json")
        self.assertEqual(dg.resolve_harness(self.environ, self.project), "")


class FirstPartyFleetTest(unittest.TestCase):
    """The list in code and the agent files that declare `mode: subagent`."""

    def declared(self):
        agents = os.path.join(HERE, "..", "agentic")
        found = set()
        for path in glob.glob(os.path.join(agents, "*", "agents", "*.md")):
            with open(path, encoding="utf-8") as handle:
                text = handle.read()
            if not text.startswith("---"):
                continue
            front = text.split("---", 2)[1]
            name = mode = ""
            for line in front.splitlines():
                key, _, value = line.partition(":")
                if key.strip() == "name":
                    name = value.strip()
                elif key.strip() == "mode":
                    mode = value.strip()
            if mode == "subagent" and name:
                found.add(name)
        return found

    def test_the_code_list_matches_the_agent_files(self):
        # A new `mode: subagent` agent must be added to FIRST_PARTY, and a removed
        # one must not linger there.
        self.assertEqual(self.declared(), set(dg.FIRST_PARTY))

    def test_the_scan_found_the_fleet(self):
        self.assertGreaterEqual(len(self.declared()), 10)


class DispatchTest(unittest.TestCase):
    def test_unknown_harness_yields_nothing(self):
        self.assertEqual(dg.for_session("ses_x", "opencode", {}), [])

    def test_unknown_session_yields_nothing(self):
        self.assertEqual(dg.for_session("unknown", dg.OPENCODE_V2, {}), [])

    def test_harness_is_read_from_the_environment(self):
        with mock.patch.dict(os.environ, {dg.HARNESS_ENV: "opencode-v1"}):
            self.assertEqual(dg.for_session("ses_x", None, dict(os.environ)), [])


class DbPathParityTest(unittest.TestCase):
    """The skill script cannot import the harness module, so it mirrors it."""

    def assert_parity(self, environ):
        sys.path.insert(0, OPENCODE_V2_DIR)
        try:
            import opencode_db
        finally:
            sys.path.remove(OPENCODE_V2_DIR)
        with mock.patch.dict(os.environ, environ, clear=False):
            expected = opencode_db.resolve_db_path()
        self.assertEqual(dg._opencode_db_path(environ), expected)

    def test_default_location(self):
        self.assert_parity({"XDG_DATA_HOME": "/tmp/xdg"})

    def test_explicit_override_wins(self):
        self.assert_parity({dg.OPENCODE_DB_ENV: "/tmp/explicit.db"})


if __name__ == "__main__":
    unittest.main()
