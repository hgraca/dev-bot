#!/usr/bin/env python3
"""Unit tests for the opencode-v2 session-usage adapter."""
import json
import os
import sqlite3
import tempfile
import unittest

from session_usage import gather

SESSION_ID = "ses_fixture"

DEEPSEEK = {"id": "deepseek-flash", "providerID": "deepseek", "variant": "high"}


def build_db(path, messages, session_model=None, session_id=SESSION_ID):
    """Create a minimal v2 database with the columns the adapter reads."""
    conn = sqlite3.connect(path)
    conn.executescript(
        """
        CREATE TABLE session_v2 (id text PRIMARY KEY, model text);
        CREATE TABLE session_message (
            session_id text NOT NULL,
            type text NOT NULL,
            seq integer NOT NULL,
            data text NOT NULL
        );
        """
    )
    conn.execute(
        "INSERT INTO session_v2 (id, model) VALUES (?, ?)",
        (session_id, json.dumps(session_model) if session_model is not None else None),
    )
    for index, payload in enumerate(messages):
        conn.execute(
            "INSERT INTO session_message (session_id, type, seq, data) VALUES (?, ?, ?, ?)",
            (session_id, "assistant", index, json.dumps(payload)),
        )
    conn.commit()
    conn.close()


def assistant(tokens=0, model=None):
    payload = {"content": [], "tokens": {"input": tokens, "output": 0}}
    if model is not None:
        payload["model"] = model
    return payload


class GatherTest(unittest.TestCase):
    def setUp(self):
        self._dir = tempfile.TemporaryDirectory()
        self.db = os.path.join(self._dir.name, "opencode.db")

    def tearDown(self):
        self._dir.cleanup()

    def test_reads_the_model_from_the_session_row(self):
        build_db(self.db, [assistant(277304)], session_model=DEEPSEEK)

        report = gather(SESSION_ID, self.db)

        self.assertEqual(report["context_tokens"], 277304)
        self.assertEqual(report["provider"], "deepseek")
        self.assertEqual(report["model"], "deepseek-flash")

    def test_falls_back_to_the_message_model_when_the_session_row_is_null(self):
        # 2.3.2 leaves session_v2.model NULL while every assistant row records
        # the model, which left the limit unresolvable and the percent null.
        build_db(self.db, [assistant(148899, model=DEEPSEEK)], session_model=None)

        report = gather(SESSION_ID, self.db)

        self.assertEqual(report["provider"], "deepseek")
        self.assertEqual(report["model"], "deepseek-flash")
        self.assertEqual(report["context_tokens"], 148899)

    def test_session_row_wins_over_the_message_model(self):
        build_db(
            self.db,
            [assistant(42, model={"id": "other-model", "providerID": "other"})],
            session_model=DEEPSEEK,
        )

        report = gather(SESSION_ID, self.db)

        self.assertEqual(report["model"], "deepseek-flash")

    def test_unknown_model_stays_empty_rather_than_erroring(self):
        build_db(self.db, [assistant(500)], session_model=None)

        report = gather(SESSION_ID, self.db)

        self.assertEqual(report["provider"], "")
        self.assertEqual(report["model"], "")
        self.assertEqual(report["context_tokens"], 500)

    def test_walks_back_past_a_zero_token_row_for_both_values(self):
        build_db(
            self.db,
            [assistant(1200, model=DEEPSEEK), assistant(0)],
            session_model=None,
        )

        report = gather(SESSION_ID, self.db)

        self.assertEqual(report["context_tokens"], 1200)
        self.assertEqual(report["model"], "deepseek-flash")

    def test_pairs_the_model_with_the_row_that_supplied_the_usage(self):
        # A newer in-flight row recording another model must not lend its limit
        # to the token count of the row that actually supplied it.
        build_db(
            self.db,
            [
                assistant(1200, model={"id": "model-a", "providerID": "prov"}),
                assistant(0, model={"id": "model-b", "providerID": "prov"}),
            ],
            session_model=None,
        )

        report = gather(SESSION_ID, self.db)

        self.assertEqual(report["context_tokens"], 1200)
        self.assertEqual(report["model"], "model-a")

    def test_a_zero_token_row_supplies_no_model_of_its_own(self):
        build_db(
            self.db,
            [assistant(0, model={"id": "model-b", "providerID": "prov"})],
            session_model=None,
        )

        self.assertEqual(gather(SESSION_ID, self.db)["error"], "no-usage")

    def test_reads_modelID_when_the_metadata_uses_it(self):
        build_db(
            self.db,
            [assistant(42, model={"modelID": "deepseek-flash", "providerID": "deepseek"})],
            session_model=None,
        )

        report = gather(SESSION_ID, self.db)

        self.assertEqual(report["model"], "deepseek-flash")
        self.assertEqual(report["provider"], "deepseek")

    def test_tolerates_a_non_object_cache(self):
        # One malformed row must not turn the whole reading into a traceback.
        build_db(
            self.db,
            [{"content": [], "tokens": {"input": 90, "cache": "oops"}}],
            session_model=DEEPSEEK,
        )

        report = gather(SESSION_ID, self.db)

        self.assertEqual(report["context_tokens"], 90)
        self.assertEqual(report["model"], "deepseek-flash")

    def test_survives_a_non_numeric_token_count(self):
        # A malformed historical row must not become a traceback.
        build_db(
            self.db,
            [{"content": [], "tokens": {"input": "bad", "output": None}}],
            session_model=DEEPSEEK,
        )

        self.assertEqual(gather(SESSION_ID, self.db)["error"], "no-usage")

    def test_unknown_session_reports_an_error(self):
        build_db(self.db, [assistant(1)])

        report = gather("ses_absent", self.db)

        self.assertEqual(report["error"], "unknown-session")

    def test_session_without_usage_reports_no_usage(self):
        build_db(self.db, [assistant(0)], session_model=DEEPSEEK)

        report = gather(SESSION_ID, self.db)

        self.assertEqual(report["error"], "no-usage")

    def test_missing_database_reports_an_error(self):
        report = gather(SESSION_ID, os.path.join(self._dir.name, "absent.db"))

        self.assertEqual(report["error"], "no-database")


if __name__ == "__main__":
    unittest.main()
