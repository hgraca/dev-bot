#!/usr/bin/env python3
"""Unit tests for resolve_project.py."""

import io
import json
import os
import sys
import tempfile
import unittest
from unittest.mock import patch
import contextlib  # noqa: E402
from contextlib import redirect_stdout

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import resolve_project  # noqa: E402


class ResolveProjectTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.base = os.path.realpath(self.tmp.name)
        self.a = os.path.join(self.base, "a")
        self.b = os.path.join(self.base, "ab")
        self.nested = os.path.join(self.a, "service")
        for d in (self.a, self.b, self.nested):
            os.makedirs(d, exist_ok=True)

    def tearDown(self):
        self.tmp.cleanup()

    def test_exact_match(self):
        self.assertEqual(resolve_project.resolve_project(self.a, [self.a]), self.a)

    def test_child_path_matches_project(self):
        path = os.path.join(self.a, "src", "main.py")
        os.makedirs(os.path.dirname(path), exist_ok=True)
        self.assertEqual(resolve_project.resolve_project(path, [self.a]), self.a)

    def test_longest_prefix_wins(self):
        path = os.path.join(self.nested, "file.py")
        result = resolve_project.resolve_project(path, [self.a, self.nested])
        self.assertEqual(result, self.nested)

    def test_component_boundary_no_false_match(self):
        # /ab must not match a file under /a (a naive startswith would).
        self.assertEqual(resolve_project.resolve_project(self.b, [self.a]), "")

    def test_no_match_returns_empty(self):
        self.assertEqual(resolve_project.resolve_project(self.b, [self.a]), "")

    def test_ignores_non_string_entries(self):
        self.assertEqual(resolve_project.resolve_project(self.a, [None, 42, self.a]), self.a)

    def test_load_projects_missing_config(self):
        self.assertEqual(resolve_project.load_projects(os.path.join(self.base, "nope.jsonc")), [])

    def test_load_projects_non_list(self):
        cfg = os.path.join(self.base, "cfg.jsonc")
        with open(cfg, "w") as f:
            f.write('{"projects": "oops"}')
        self.assertEqual(resolve_project.load_projects(cfg), [])

    def _write_config(self, projects):
        cfg = os.path.join(self.base, "global.jsonc")
        with open(cfg, "w") as f:
            f.write(json.dumps({"projects": projects}))
        return cfg

    def _run_main(self, argv):
        buf = io.StringIO()
        with redirect_stdout(buf):
            resolve_project.main(argv)
        return buf.getvalue().strip()

    def test_main_prints_match(self):
        cfg = self._write_config([self.a, self.nested])
        path = os.path.join(self.nested, "x.py")
        self.assertEqual(self._run_main([path, "--config", cfg]), self.nested)

    def test_main_prints_default_when_no_match(self):
        cfg = self._write_config([self.a])
        self.assertEqual(
            self._run_main([self.b, "--config", cfg, "--default", self.b]), self.b
        )

    def test_main_prints_empty_when_no_match_no_default(self):
        cfg = self._write_config([self.a])
        self.assertEqual(self._run_main([self.b, "--config", cfg]), "")

    def test_main_fails_open_on_missing_config(self):
        missing = os.path.join(self.base, "missing.jsonc")
        self.assertEqual(
            self._run_main([self.a, "--config", missing, "--default", self.a]), self.a
        )


class ResolveDirOrNameTest(unittest.TestCase):
    """A path flag that takes a directory OR a registered project name."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.base = os.path.realpath(self.tmp.name)
        self.kosmos = os.path.join(self.base, "kosmos")
        self.other = os.path.join(self.base, "other")
        self.dup = os.path.join(self.base, "nested", "kosmos")
        for d in (self.kosmos, self.other, self.dup):
            os.makedirs(d, exist_ok=True)
        self.projects = [self.kosmos, self.other]

    def tearDown(self):
        self.tmp.cleanup()

    def test_existing_directory_passes_through(self):
        sub = os.path.join(self.kosmos, "src")
        os.makedirs(sub, exist_ok=True)
        self.assertEqual(
            resolve_project.resolve_dir_or_name(sub, self.projects), (sub, [])
        )

    def test_project_name_resolves(self):
        self.assertEqual(
            resolve_project.resolve_dir_or_name("kosmos", self.projects),
            (self.kosmos, []),
        )

    def test_unknown_name_is_not_found(self):
        self.assertEqual(resolve_project.resolve_dir_or_name("nope", self.projects), ("", []))

    def test_trailing_separator_name_resolves(self):
        self.assertEqual(
            resolve_project.resolve_dir_or_name("kosmos/", self.projects),
            (self.kosmos, []),
        )

    def test_trailing_separator_missing_path_not_name_matched(self):
        self.assertEqual(
            resolve_project.resolve_dir_or_name("/nonexistent/kosmos/", self.projects),
            ("", []),
        )

    def test_missing_path_never_name_matches(self):
        # A value with a separator is a path: /nonexistent/kosmos must not be
        # answered with the registered project whose basename is "kosmos".
        self.assertEqual(
            resolve_project.resolve_dir_or_name("/nonexistent/kosmos", self.projects),
            ("", []),
        )

    def test_ambiguous_name_lists_both_candidates(self):
        resolved, candidates = resolve_project.resolve_dir_or_name(
            "kosmos", [self.kosmos, self.dup]
        )
        self.assertEqual(resolved, "")
        self.assertEqual(candidates, [self.kosmos, self.dup])

    def test_same_path_registered_twice_is_not_ambiguous(self):
        self.assertEqual(
            resolve_project.resolve_dir_or_name("kosmos", [self.kosmos, self.kosmos]),
            (self.kosmos, []),
        )

    def test_dir_arg_takes_directory_or_name(self):
        cfg = self._write_config(self.projects)
        self.assertEqual(resolve_project.resolve_dir_arg(self.other, cfg), self.other)
        self.assertEqual(resolve_project.resolve_dir_arg("kosmos", cfg), self.kosmos)

    def test_dir_arg_takes_trailing_separator_name(self):
        cfg = self._write_config(self.projects)
        self.assertEqual(resolve_project.resolve_dir_arg("kosmos/", cfg), self.kosmos)

    def test_dir_arg_raises_on_unknown_name(self):
        cfg = self._write_config(self.projects)
        with self.assertRaises(ValueError) as ctx:
            resolve_project.resolve_dir_arg("nope", cfg)
        self.assertIn("no registered project name", str(ctx.exception))

    def test_dir_arg_unknown_trailing_separator_name_is_a_name_error(self):
        cfg = self._write_config(self.projects)
        with self.assertRaises(ValueError) as ctx:
            resolve_project.resolve_dir_arg("nope/", cfg)
        self.assertIn("no registered project name", str(ctx.exception))

    def test_dir_arg_raises_on_ambiguous_name(self):
        cfg = self._write_config([self.kosmos, self.dup])
        with self.assertRaises(ValueError) as ctx:
            resolve_project.resolve_dir_arg("kosmos", cfg)
        self.assertIn(self.kosmos, str(ctx.exception))
        self.assertIn(self.dup, str(ctx.exception))

    def test_resolve_name_if_needed_leaves_a_path_alone(self):
        cfg = self._write_config(self.projects)
        self.assertEqual(
            resolve_project.resolve_name_if_needed("/nonexistent/x", "--cwd", cfg),
            "/nonexistent/x",
        )
        self.assertEqual(
            resolve_project.resolve_name_if_needed(self.other, "--cwd", cfg), self.other
        )

    def test_resolve_name_if_needed_resolves_a_bare_name(self):
        cfg = self._write_config(self.projects)
        self.assertEqual(
            resolve_project.resolve_name_if_needed("kosmos", "--cwd", cfg), self.kosmos
        )

    def test_resolve_name_if_needed_resolves_a_trailing_separator_name(self):
        cfg = self._write_config(self.projects)
        self.assertEqual(
            resolve_project.resolve_name_if_needed("kosmos/", "--cwd", cfg), self.kosmos
        )

    def test_resolve_flag_exits_2_with_the_flag_name(self):
        cfg = self._write_config(self.projects)
        self.assertEqual(
            resolve_project.resolve_flag("kosmos", "--cwd", cfg), self.kosmos
        )
        err = io.StringIO()
        with contextlib.redirect_stderr(err), self.assertRaises(SystemExit) as ctx:
            resolve_project.resolve_flag("nope", "--cwd", cfg)
        self.assertEqual(ctx.exception.code, 2)
        self.assertIn("ERROR: --cwd: ", err.getvalue())

    def _main(self, argv):
        out, err = io.StringIO(), io.StringIO()
        with redirect_stdout(out), contextlib.redirect_stderr(err):
            rc = resolve_project.main(argv)
        return rc, out.getvalue().strip(), err.getvalue()

    def _write_config(self, projects):
        cfg = os.path.join(self.base, "global.jsonc")
        with open(cfg, "w") as f:
            f.write(json.dumps({"projects": projects}))
        return cfg

    def test_cli_resolves_name(self):
        cfg = self._write_config(self.projects)
        rc, out, _ = self._main(["--dir-or-name", "kosmos", "--config", cfg])
        self.assertEqual((rc, out), (0, self.kosmos))

    def test_cli_exits_3_on_unknown(self):
        cfg = self._write_config(self.projects)
        rc, out, err = self._main(["--dir-or-name", "nope", "--config", cfg])
        self.assertEqual(rc, 3)
        self.assertEqual(out, "")
        self.assertIn("no registered project name", err)

    def test_cli_unknown_trailing_separator_name_is_a_name_error(self):
        cfg = self._write_config(self.projects)
        rc, _, err = self._main(["--dir-or-name", "nope/", "--config", cfg])
        self.assertEqual(rc, 3)
        self.assertIn("no registered project name", err)

    def test_cli_missing_path_reports_missing_directory(self):
        cfg = self._write_config(self.projects)
        rc, _, err = self._main(
            ["--dir-or-name", "/nonexistent/kosmos", "--config", cfg]
        )
        self.assertEqual(rc, 3)
        self.assertIn("no such project directory", err)

    def test_cli_exits_4_on_ambiguous(self):
        cfg = self._write_config([self.kosmos, self.dup])
        rc, out, err = self._main(["--dir-or-name", "kosmos", "--config", cfg])
        self.assertEqual(rc, 4)
        self.assertEqual(out, "")
        self.assertIn(self.dup, err)
        self.assertIn(self.kosmos, err)


class ResolveSettingTest(unittest.TestCase):
    """The one implementation of project-first → global → default.

    The rule used to be copied into several readers (the bash getters,
    project-for-path, project-memory, search-memories). These pin the
    behaviours those callers depend on, so a change here cannot silently
    change what the shell reads.
    """

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.base = os.path.realpath(self.tmp.name)
        self.project = os.path.join(self.base, "project")
        os.makedirs(self.project, exist_ok=True)
        self.project_config = os.path.join(self.project, ".devbot.project.jsonc")
        self.global_config = os.path.join(self.base, "global.jsonc")

    def tearDown(self):
        self.tmp.cleanup()

    def _write(self, path, body):
        with open(path, "w", encoding="utf-8") as f:
            f.write(body)

    def test_project_value_wins_over_global(self):
        self._write(self.project_config, '{"devbot_dir": ".state"}')
        self._write(self.global_config, '{"devbot_dir": ".agents"}')
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, self.project, "devbot_dir"
            ),
            ".state",
        )

    def test_empty_project_value_falls_through_to_global(self):
        # Matches the `-z` test the bash getter has always used: an empty string
        # is "not stated", not "stated as empty".
        self._write(self.project_config, '{"devbot_dir": ""}')
        self._write(self.global_config, '{"devbot_dir": ".state"}')
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, self.project, "devbot_dir"
            ),
            ".state",
        )

    def test_explicit_project_false_does_not_fall_through(self):
        # The commit_memory bug: an explicit project `false` must beat a global
        # `true`, so the value comes back as a bool, not as text and not as the
        # global value.
        self._write(self.project_config, '{"commit_memory": false}')
        self._write(self.global_config, '{"commit_memory": true}')
        self.assertIs(
            resolve_project.resolve_setting(
                self.global_config, self.project, "commit_memory"
            ),
            False,
        )

    def test_missing_key_returns_the_default(self):
        self._write(self.project_config, '{"devbot_dir": ".state"}')
        self._write(self.global_config, '{"devbot_dir": ".agents"}')
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, self.project, "harness", "opencode"
            ),
            "opencode",
        )

    def test_missing_configs_return_the_default(self):
        self.assertEqual(
            resolve_project.resolve_setting(
                os.path.join(self.base, "nope.jsonc"), self.project, "x", "d"
            ),
            "d",
        )

    def test_workspace_section_is_read(self):
        self._write(self.project_config, '{"workspace": {"workflow": "trunk"}}')
        self._write(self.global_config, '{"workspace": {"workflow": "worktrees"}}')
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, self.project, "workflow", "", "workspace"
            ),
            "trunk",
        )

    def test_malformed_config_is_reported_and_skipped(self):
        # A parse error must not read as "no value": it goes to stderr (the MCP
        # log) and the global config still answers.
        self._write(self.project_config, "{ not json")
        self._write(self.global_config, '{"devbot_dir": ".state"}')
        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr):
            value = resolve_project.resolve_setting(
                self.global_config, self.project, "devbot_dir"
            )
        self.assertEqual(value, ".state")
        self.assertIn("WARNING", stderr.getvalue())

    def test_as_text_matches_the_read_jsonc_encoding(self):
        # _devbot_get_config compares this text in bash (`== "false"`).
        self.assertEqual(resolve_project.as_text("x"), "x")
        self.assertEqual(resolve_project.as_text(False), "false")
        self.assertEqual(resolve_project.as_text(True), "true")
        self.assertEqual(resolve_project.as_text(["a"]), '["a"]')
        self.assertEqual(resolve_project.as_text(None), "")

    def _write_child_polyrepo(self, child_body):
        poly = os.path.join(self.base, "poly")
        child = os.path.join(self.base, "child")
        os.makedirs(poly, exist_ok=True)
        os.makedirs(child, exist_ok=True)
        self._write(
            os.path.join(poly, ".devbot.project.jsonc"),
            '{"project_name": "<ORG>", "devbot_dir": ".state", '
            '"workspace": {"type": "polyrepo", "workflow": "trunk"}}',
        )
        self._write(os.path.join(child, ".devbot.project.jsonc"), child_body)
        self._write(self.global_config, json.dumps({"projects": [poly, child]}))
        return poly, child

    def test_child_settings_come_from_the_polyrepo_in_a_polyrepo_session(self):
        poly, child = self._write_child_polyrepo(
            '{"workspace": {"workflow": "worktrees"}, "devbot_dir": ".child"}'
        )
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, child, "workflow", "", "workspace", poly
            ),
            "trunk",
        )
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, child, "devbot_dir", session_root=poly
            ),
            ".state",
        )
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, child, "type", "repo", "workspace", poly
            ),
            "repo",
        )
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, poly, "type", "repo", "workspace", poly
            ),
            "polyrepo",
        )

    def test_child_identity_keys_stay_the_targets_own(self):
        poly, child = self._write_child_polyrepo(
            '{"project_name": "child-name", "devbot_dir": ".child"}'
        )
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, child, "project_name", session_root=poly
            ),
            "child-name",
        )
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, child, "project_name", session_root=child
            ),
            "child-name",
        )

    def test_a_session_outside_the_polyrepo_keeps_the_childs_own_config(self):
        poly, child = self._write_child_polyrepo('{"devbot_dir": ".child"}')
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, child, "devbot_dir", session_root=child
            ),
            ".child",
        )
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, child, "devbot_dir", session_root=self.base
            ),
            ".child",
        )

    def test_child_under_a_worktree_path_is_governed_too(self):
        poly, child = self._write_child_polyrepo('{"devbot_dir": ".child"}')
        worktree = os.path.join(child, ".agents", "worktrees", "feat-x")
        os.makedirs(worktree, exist_ok=True)
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, worktree, "devbot_dir", ".agents", session_root=poly
            ),
            ".state",
        )

    def test_unregistered_project_keeps_its_own_config(self):
        self._write_child_polyrepo('{"devbot_dir": ".child"}')
        loose = os.path.join(self.base, "loose")
        os.makedirs(loose, exist_ok=True)
        self._write(os.path.join(loose, ".devbot.project.jsonc"), '{"devbot_dir": ".loose"}')
        self.assertEqual(
            resolve_project.resolve_setting(self.global_config, loose, "devbot_dir"),
            ".loose",
        )

    def test_two_polyrepos_leave_the_other_polyrepo_its_own_config(self):
        poly, child = self._write_child_polyrepo('{"devbot_dir": ".child"}')
        other = os.path.join(self.base, "poly2")
        os.makedirs(other, exist_ok=True)
        self._write(
            os.path.join(other, ".devbot.project.jsonc"),
            '{"workspace": {"type": "polyrepo"}, "devbot_dir": ".other"}',
        )
        self._write(
            self.global_config, json.dumps({"projects": [poly, child, other]})
        )
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, other, "devbot_dir", session_root=poly
            ),
            ".other",
        )
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, child, "devbot_dir", session_root=poly
            ),
            ".state",
        )

    def test_a_config_edit_is_noticed_behind_the_cache(self):
        poly, child = self._write_child_polyrepo('{"devbot_dir": ".child"}')
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, child, "devbot_dir", session_root=poly
            ),
            ".state",
        )
        self._write(
            os.path.join(poly, ".devbot.project.jsonc"),
            '{"devbot_dir": ".other", "workspace": {"type": "polyrepo"}}',
        )
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, child, "devbot_dir", session_root=poly
            ),
            ".other",
        )

    def test_a_new_polyrepo_is_noticed_after_an_earlier_lookup(self):
        poly = os.path.join(self.base, "poly")
        child = os.path.join(self.base, "child")
        os.makedirs(poly, exist_ok=True)
        os.makedirs(child, exist_ok=True)
        self._write(os.path.join(child, ".devbot.project.jsonc"), '{"devbot_dir": ".child"}')
        self._write(
            os.path.join(poly, ".devbot.project.jsonc"),
            '{"devbot_dir": ".shared", "workspace": {"type": "polyrepo"}}',
        )
        self._write(self.global_config, json.dumps({"projects": [child]}))
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, child, "devbot_dir", session_root=poly
            ),
            ".child",
        )
        self._write(self.global_config, json.dumps({"projects": [child, poly]}))
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, child, "devbot_dir", session_root=poly
            ),
            ".shared",
        )

    def test_cli_governing_prints_the_polyrepo_for_a_child(self):
        poly, child = self._write_child_polyrepo('{"devbot_dir": ".child"}')
        for path, expected in ((child, poly), (poly, poly), (self.project, self.project)):
            buf = io.StringIO()
            with redirect_stdout(buf):
                resolve_project.main(
                    [
                        "--governing",
                        path,
                        "--session-root",
                        poly,
                        "--config",
                        self.global_config,
                    ]
                )
            self.assertEqual(buf.getvalue().strip(), expected)

    def test_cli_governing_outside_a_polyrepo_session_keeps_the_target(self):
        _, child = self._write_child_polyrepo('{"devbot_dir": ".child"}')
        buf = io.StringIO()
        with redirect_stdout(buf):
            resolve_project.main(
                [
                    "--governing",
                    child,
                    "--session-root",
                    child,
                    "--config",
                    self.global_config,
                ]
            )
        self.assertEqual(buf.getvalue().strip(), child)

    def test_cli_setting_mode_prints_the_value(self):
        self._write(self.project_config, '{"devbot_dir": ".state"}')
        buf = io.StringIO()
        with redirect_stdout(buf):
            resolve_project.main(
                [
                    "--setting",
                    "devbot_dir",
                    "--project-root",
                    self.project,
                    "--config",
                    self.global_config,
                ]
            )
        self.assertEqual(buf.getvalue().strip(), ".state")

    def test_map_setting_merges_project_over_global(self):
        self._write(self.project_config, '{"modules": {"signoz": false}}')
        self._write(
            self.global_config, '{"modules": {"qmd": false, "signoz": true}}'
        )
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, self.project, "modules", {}
            ),
            {"qmd": False, "signoz": False},
        )

    def test_modules_merge_ignores_the_child_in_a_polyrepo_session(self):
        poly, child = self._write_child_polyrepo(
            '{"modules": {"signoz": false, "herdr": true}}'
        )
        self._write(
            os.path.join(poly, ".devbot.project.jsonc"),
            '{"workspace": {"type": "polyrepo"}, "modules": {"signoz": true}}',
        )
        self._write(self.global_config, json.dumps({"projects": [poly, child]}))
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, child, "modules", {}, session_root=poly
            ),
            {"signoz": True},
        )

    def test_datasources_is_the_governing_selection_not_the_global_catalogue(self):
        poly, child = self._write_child_polyrepo(
            '{"datasources": ["db-child"]}'
        )
        self._write(
            os.path.join(poly, ".devbot.project.jsonc"),
            '{"workspace": {"type": "polyrepo"}, "datasources": ["db-poly"]}',
        )
        self._write(
            self.global_config,
            json.dumps(
                {
                    "projects": [poly, child],
                    "datasources": {"catalogue-a": {"type": "mysql"}},
                }
            ),
        )
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, child, "datasources", [], session_root=poly
            ),
            ["db-poly"],
        )
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, poly, "datasources", []
            ),
            ["db-poly"],
        )

    def test_datasources_is_empty_when_the_project_selects_none(self):
        self._write(
            self.global_config, '{"datasources": {"catalogue-a": {"type": "mysql"}}}'
        )
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, self.project, "datasources", []
            ),
            [],
        )

    def test_datasources_without_a_project_root_takes_the_default(self):
        self._write(self.global_config, '{"datasources": ["misconfigured-as-list"]}')
        self.assertEqual(
            resolve_project.resolve_setting(
                self.global_config, "", "datasources", []
            ),
            [],
        )

    def test_config_path_defaults_to_the_machine_config(self):
        self._write(self.global_config, '{"devbot_dir": ".global"}')
        with patch.dict(
            os.environ, {"DEV_BOT_GLOBAL_CONFIG": self.global_config}
        ):
            self.assertEqual(
                resolve_project.resolve_setting(
                    project_root=self.project, name="devbot_dir"
                ),
                ".global",
            )

    def test_an_empty_config_path_skips_the_global_fallback(self):
        self._write(self.project_config, '{"workspace": {"type": "repo"}}')
        self._write(self.global_config, '{"workspace": {"type": "polyrepo"}}')
        self.assertEqual(
            resolve_project.resolve_setting(
                "", self.project, "type", "", section="workspace"
            ),
            "repo",
        )


if __name__ == "__main__":
    unittest.main()
