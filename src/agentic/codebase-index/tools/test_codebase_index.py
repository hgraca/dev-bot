#!/usr/bin/env python3
"""Unit tests for the codebase-index facade dispatcher.

The two engines are stubbed at their boundary — `mcp_call` for the gateway and
`subprocess.run` for the package CLI — so nothing here needs a running engine.
"""

import contextlib
import importlib.util
import io
import json
import os
import pathlib
import unittest
from unittest import mock

_MODULE_PATH = pathlib.Path(__file__).with_name("codebase-index.py")
_spec = importlib.util.spec_from_file_location("codebase_index_facade", _MODULE_PATH)
facade = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(facade)


class _Base(unittest.TestCase):
    def setUp(self):
        self.tmp = pathlib.Path(self.id().replace(".", "_"))
        self.tmp = pathlib.Path(__import__("tempfile").mkdtemp())
        self.addCleanup(lambda: __import__("shutil").rmtree(self.tmp, ignore_errors=True))

    def _checkout(self, name="checkout", subdir="src"):
        root = self.tmp / name
        (root / subdir).mkdir(parents=True)
        return str(root)

    def _write_global(self, body):
        (self.tmp / ".devbot.global.jsonc").write_text(body)

    def _patch_root(self):
        patcher = mock.patch.object(facade, "_devbot_root", return_value=str(self.tmp))
        patcher.start()
        self.addCleanup(patcher.stop)


class TestProvider(_Base):
    def test_defaults_to_codebase_memory(self):
        self._patch_root()
        self.assertEqual(facade.provider(self._checkout()), "codebase-memory")

    def test_reads_the_selected_engine(self):
        self._patch_root()
        self._write_global('{"codebase_index_provider": "opencodebase-index"}')
        self.assertEqual(facade.provider(self._checkout()), "opencodebase-index")

    def test_normalises_the_pre_1_26_alias(self):
        self._patch_root()
        self._write_global('{"codebase_index_provider": "codebase-index"}')
        self.assertEqual(facade.provider(self._checkout()), "opencodebase-index")

    def test_an_unknown_value_falls_back_to_the_default(self):
        self._patch_root()
        self._write_global('{"codebase_index_provider": "bogus"}')
        self.assertEqual(facade.provider(self._checkout()), "codebase-memory")


class TestHarnessMode(_Base):
    def test_opencode_is_the_default(self):
        self._patch_root()
        self.assertEqual(facade.harness_mode(self._checkout()), "opencode")

    def test_claudecode_maps_to_claude(self):
        self._patch_root()
        self._write_global('{"harness": "claudecode"}')
        self.assertEqual(facade.harness_mode(self._checkout()), "claude")


class TestIndexRoot(_Base):
    def test_prefers_src(self):
        root = self._checkout(subdir="src")
        (pathlib.Path(root) / "app").mkdir()
        self.assertEqual(facade.index_root(root), os.path.join(root, "src"))

    def test_falls_back_to_app(self):
        root = self._checkout(subdir="app")
        self.assertEqual(facade.index_root(root), os.path.join(root, "app"))

    def test_falls_back_to_the_checkout(self):
        root = self._checkout(subdir="lib")
        self.assertEqual(facade.index_root(root), root)


class TestCodebaseMemoryDispatch(_Base):
    """The gateway is stubbed, so these assert the mapping, not the transport."""

    def setUp(self):
        super().setUp()
        self._patch_root()
        self.root = self._checkout()
        self.calls = []

    def _dispatch(self, verb, positional=(), opts=None):
        def fake_call(tool, arguments, timeout=None):
            self.calls.append((tool, arguments))
            if tool == "list_projects":
                return {"text": json.dumps(
                    {"projects": [{"name": "slug", "root_path": self.root + "/src"}]}
                )}
            return {"text": "ok"}

        arguments = {"project": self.root}
        arguments.update(opts or {})
        with mock.patch.object(facade, "mcp_call", side_effect=fake_call):
            return facade.cm_dispatch(verb, list(positional), arguments)

    def test_reindex_indexes_the_engine_root(self):
        self.assertEqual(self._dispatch("reindex-codebase"), 0)
        self.assertEqual(self.calls[-1], ("index_repository",
                                          {"repo_path": self.root + "/src"}))

    def test_search_maps_to_the_graph_search(self):
        self.assertEqual(self._dispatch("search-codebase", ["retry"], {"limit": 5}), 0)
        self.assertEqual(self.calls[-1][0], "search_graph")
        self.assertEqual(self.calls[-1][1]["query"], "retry")
        self.assertEqual(self.calls[-1][1]["limit"], 5)
        self.assertEqual(self.calls[-1][1]["project"], "slug")

    def test_read_symbol_maps_to_the_snippet(self):
        self.assertEqual(self._dispatch("read-codebase-symbol", ["Foo.bar"]), 0)
        self.assertEqual(self.calls[-1], ("get_code_snippet",
                                          {"project": "slug", "qualified_name": "Foo.bar"}))

    def test_trace_maps_callers_onto_inbound(self):
        self.assertEqual(
            self._dispatch("trace-codebase-calls", ["Foo"], {"direction": "callers"}), 0
        )
        self.assertEqual(self.calls[-1][0], "trace_path")
        self.assertEqual(self.calls[-1][1]["direction"], "inbound")
        self.assertEqual(self.calls[-1][1]["function_name"], "Foo")

    def test_trace_defaults_to_callers(self):
        self._dispatch("trace-codebase-calls", ["Foo"])
        self.assertEqual(self.calls[-1][1]["direction"], "inbound")

    def test_status_maps_to_index_status(self):
        self._dispatch("report-codebase-status")
        self.assertEqual(self.calls[-1], ("index_status", {"project": "slug"}))

    def test_detect_changes_maps_to_the_blast_radius(self):
        self._dispatch("detect-codebase-changes", (), {"depth": 4})
        self.assertEqual(self.calls[-1][0], "detect_changes")
        self.assertEqual(self.calls[-1][1]["depth"], 4)

    def test_architecture_passes_aspects_through(self):
        self._dispatch("summarize-codebase-architecture", (),
                       {"aspects": "routes,hotspots"})
        self.assertEqual(self.calls[-1][1]["aspects"], ["routes", "hotspots"])

    def test_graph_query_maps_to_the_cypher_tool(self):
        self._dispatch("query-codebase-graph", ["MATCH (n) RETURN n"],
                       {"max-rows": 10})
        self.assertEqual(self.calls[-1][0], "query_graph")
        self.assertEqual(self.calls[-1][1]["max_rows"], 10)

    def test_an_unindexed_checkout_fails_instead_of_guessing_a_slug(self):
        def fake_call(tool, arguments, timeout=None):
            if tool == "list_projects":
                return {"text": json.dumps({"projects": []})}
            raise AssertionError("no gateway call expected for an unindexed checkout")

        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr):
            with mock.patch.object(facade, "mcp_call", side_effect=fake_call):
                code = facade.cm_dispatch("search-codebase", ["retry"], {"project": self.root})
        self.assertEqual(code, 1)
        self.assertIn("no indexed project root", stderr.getvalue())
        self.assertIn("reindex-codebase", stderr.getvalue())

    def test_a_sibling_nested_project_is_not_taken_for_the_index_root(self):
        def fake_call(tool, arguments, timeout=None):
            if tool == "list_projects":
                return {"text": json.dumps(
                    {"projects": [{"name": "docs-slug", "root_path": self.root + "/docs"}]}
                )}
            raise AssertionError("no gateway call expected for an unindexed checkout")

        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr):
            with mock.patch.object(facade, "mcp_call", side_effect=fake_call):
                code = facade.cm_dispatch("search-codebase", ["retry"], {"project": self.root})
        self.assertEqual(code, 1)
        self.assertIn("no indexed project root", stderr.getvalue())

    def test_a_root_nested_inside_the_index_root_is_resolved(self):
        def fake_call(tool, arguments, timeout=None):
            if tool == "list_projects":
                return {"text": json.dumps(
                    {"projects": [{"name": "nested", "root_path": self.root + "/src/Domain"}]}
                )}
            self.calls.append((tool, arguments))
            return {"text": "ok"}

        with mock.patch.object(facade, "mcp_call", side_effect=fake_call):
            code = facade.cm_dispatch("search-codebase", ["retry"], {"project": self.root})
        self.assertEqual(code, 0)
        self.assertEqual(self.calls[-1][1]["project"], "nested")

    def test_a_project_registered_past_the_first_page_is_found(self):
        page = [{"name": "filler-%d" % i, "root_path": "/elsewhere/%d" % i} for i in range(200)]
        seen = []

        def fake_call(tool, arguments, timeout=None):
            if tool == "list_projects":
                seen.append(arguments.get("offset"))
                entries = page if arguments.get("offset", 0) == 0 else [
                    {"name": "second-page", "root_path": self.root + "/src"}
                ]
                return {"text": json.dumps({"projects": entries})}
            return {"text": "ok"}

        with mock.patch.object(facade, "mcp_call", side_effect=fake_call):
            code = facade.cm_dispatch("search-codebase", ["retry"], {"project": self.root})
        self.assertEqual(code, 0)
        self.assertEqual(seen, [0, 200])

    def test_a_failed_tool_call_is_an_error_exit(self):
        with mock.patch.object(facade, "mcp_call",
                               return_value={"error": "boom"}):
            self.assertEqual(facade.cm_dispatch("report-codebase-status", [], {}), 1)


class TestOpencodebaseIndexDispatch(_Base):
    """The package CLI is stubbed; these assert the argv the facade builds."""

    def setUp(self):
        super().setUp()
        self._patch_root()
        self.root = self._checkout()
        self.commands = []
        self.env = mock.patch.dict(os.environ, {"CODEBASE_INDEX_CBI": "cbi"})
        self.env.start()
        self.addCleanup(self.env.stop)

    def _dispatch(self, verb, positional=(), opts=None, returncode=0, stdout="ok"):
        def fake_run(command, **kwargs):
            self.commands.append(command)
            return mock.Mock(returncode=returncode, stdout=stdout, stderr="")
        arguments = {"project": self.root}
        arguments.update(opts or {})
        with mock.patch.object(facade.subprocess, "run", side_effect=fake_run):
            return facade.cbi_dispatch(verb, list(positional), arguments)

    def test_reindex_runs_the_index_subcommand(self):
        self.assertEqual(self._dispatch("reindex-codebase"), 0)
        self.assertEqual(self.commands[-1][:2], ["cbi", "index"])
        self.assertIn("--project", self.commands[-1])

    def test_search_carries_the_limit(self):
        self._dispatch("search-codebase", ["retry"], {"limit": 3})
        self.assertEqual(self.commands[-1][:4], ["cbi", "search", "retry", "--limit"])
        self.assertIn("3", self.commands[-1])

    def test_read_symbol_runs_definition(self):
        self._dispatch("read-codebase-symbol", ["Foo"])
        self.assertEqual(self.commands[-1][:3], ["cbi", "definition", "Foo"])

    def test_trace_maps_callees_onto_the_graph_edge(self):
        self._dispatch("trace-codebase-calls", ["Foo"], {"direction": "callees"})
        self.assertEqual(self.commands[-1][:4], ["cbi", "graph", "callees", "Foo"])

    def test_trace_defaults_to_callers(self):
        self._dispatch("trace-codebase-calls", ["Foo"])
        self.assertEqual(self.commands[-1][:3], ["cbi", "graph", "callers"])

    def test_both_directions_run_one_query_per_edge(self):
        self.assertEqual(
            self._dispatch("trace-codebase-calls", ["Foo"], {"direction": "both"}), 0
        )
        cbi = [c for c in self.commands if c[0] == "cbi"]
        self.assertEqual([c[2] for c in cbi], ["callers", "callees"])

    def test_reindex_rejects_the_retired_full_flag(self):
        self._patch_root()
        self.assertEqual(facade.main(["prog", "reindex-codebase", "--full"]), 2)

    def test_status_asks_for_json(self):
        self._dispatch("report-codebase-status")
        self.assertIn("--json", self.commands[-1])

    def test_changes_are_scoped_to_the_working_tree(self):
        self._dispatch("detect-codebase-changes")
        self.assertEqual(self.commands[-1][:4], ["cbi", "impact", "--working-tree", "--json"])

    def test_architecture_is_unsupported_not_emulated(self):
        self.assertEqual(self._dispatch("summarize-codebase-architecture"), 0)
        self.assertEqual([c for c in self.commands if c[0] == "cbi"], [])

    def test_graph_query_is_unsupported(self):
        self.assertEqual(self._dispatch("query-codebase-graph", ["MATCH (n) RETURN n"]), 0)
        self.assertEqual([c for c in self.commands if c[0] == "cbi"], [])

    def test_a_failing_engine_is_an_error_exit(self):
        self.assertEqual(self._dispatch("reindex-codebase", returncode=1), 1)


class TestGatewayTransport(_Base):
    """The gateway answers text/event-stream; a JSON-RPC error is a failure."""

    def test_an_sse_framed_body_is_decoded(self):
        body = b'event: message\ndata: {"jsonrpc":"2.0","id":2,"result":{"content":[{"text":"ok"}]}}\n\n'
        self.assertEqual(facade._decode(body)["result"]["content"][0]["text"], "ok")

    def test_a_bare_json_body_is_decoded(self):
        body = b'{"jsonrpc":"2.0","id":2,"result":{"content":[{"text":"ok"}]}}'
        self.assertEqual(facade._decode(body)["result"]["content"][0]["text"], "ok")

    def test_a_non_jsonrpc_body_decodes_to_none(self):
        self.assertIsNone(facade._decode(b"<html>nope</html>"))

    def test_a_jsonrpc_error_is_an_engine_error(self):
        message = {"jsonrpc": "2.0", "id": 2, "error": {"code": -32601, "message": "nope"}}
        with mock.patch.object(facade, "_post", side_effect=[
            (200, "sid", b'{"jsonrpc":"2.0","id":1,"result":{}}'),
            (200, None, b""),
            (200, None, json.dumps(message).encode()),
        ]), mock.patch.object(facade, "_close_session"):
            result = facade.mcp_call("index_status", {})
        self.assertIn("error", result)
        self.assertIn("JSON-RPC", result["error"])


class TestGatewayPath(_Base):
    """A container-mounted checkout is addressed by its host path."""

    def setUp(self):
        super().setUp()
        self.project = pathlib.Path(self._checkout("proj"))
        (self.project / ".devbot.project.jsonc").write_text("{}")

    def _env(self, value):
        patcher = mock.patch.dict(os.environ, {"CODEBASE_MEMORY_HOST_PROJECT": value})
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_the_project_root_maps_to_the_host_root(self):
        self._env("/host/proj")
        self.assertEqual(facade.gateway_path(str(self.project)), "/host/proj")

    def test_a_worktree_keeps_its_suffix_below_the_host_root(self):
        self._env("/host/proj")
        worktree = self.project / ".agents" / "worktrees" / "feat"
        worktree.mkdir(parents=True)
        self.assertEqual(
            facade.gateway_path(str(worktree)), "/host/proj/.agents/worktrees/feat"
        )

    def test_without_a_host_project_the_local_path_is_returned(self):
        self.assertEqual(
            facade.gateway_path(str(self.project)), str(self.project.resolve())
        )


class TestEngineConfigSeeding(_Base):
    """A worktree must carry its own engine config, or it indexes the main one."""

    def _git(self, cwd, *args):
        import subprocess
        subprocess.run(["git", "-C", str(cwd)] + list(args), check=True,
                       capture_output=True)

    def test_a_main_checkout_is_not_seeded(self):
        self._patch_root()
        root = self._checkout()
        self._git(root, "init", "-q", "--initial-branch=main")
        facade._ensure_engine_config(root)
        self.assertFalse((pathlib.Path(root) / ".opencode").exists())

    def test_a_linked_worktree_gets_the_main_checkouts_config(self):
        self._patch_root()
        main = pathlib.Path(self._checkout("main"))
        self._git(main, "init", "-q", "--initial-branch=main")
        self._git(main, "config", "user.email", "t@t")
        self._git(main, "config", "user.name", "T")
        (main / "f.txt").write_text("x")
        self._git(main, "add", "-A")
        self._git(main, "commit", "-qm", "base")
        (main / ".opencode").mkdir()
        (main / ".opencode" / "codebase-index.json").write_text('{"k": "v"}')

        tree = main / ".agents" / "worktrees" / "feat"
        self._git(main, "worktree", "add", "-q", "-b", "feat", str(tree))

        facade._ensure_engine_config(str(tree))
        seeded = tree / ".opencode" / "codebase-index.json"
        self.assertTrue(seeded.is_file(), "the worktree was left without a config")
        self.assertEqual(seeded.read_text(), '{"k": "v"}')


class TestUnsupportedEnvelope(_Base):
    def test_the_envelope_names_the_verb_and_the_engine(self):
        import io
        from contextlib import redirect_stdout

        buffer = io.StringIO()
        with redirect_stdout(buffer):
            code = facade._unsupported("query-codebase-graph", "opencodebase-index")
        self.assertEqual(code, 0)
        payload = json.loads(buffer.getvalue())
        self.assertEqual(payload["status"], "unsupported")
        self.assertEqual(payload["verb"], "query-codebase-graph")
        self.assertEqual(payload["provider"], "opencodebase-index")


class TestCliParsing(_Base):
    def test_an_unknown_verb_is_a_usage_error(self):
        self.assertEqual(facade.main(["prog", "nope"]), 2)

    def test_a_missing_positional_is_a_usage_error(self):
        self.assertEqual(facade.main(["prog", "search-codebase"]), 2)

    def test_an_invalid_direction_is_a_usage_error(self):
        self._patch_root()
        self.assertEqual(
            facade.main(["prog", "trace-codebase-calls", "Foo", "--direction", "caler"]),
            2,
        )

    def test_an_unknown_flag_is_a_usage_error(self):
        self.assertEqual(facade.main(["prog", "report-codebase-status", "--bogus", "1"]), 2)

    def test_a_non_numeric_limit_is_a_usage_error(self):
        # Validation happens before dispatch, so it holds on either engine.
        self._patch_root()
        self.assertEqual(
            facade.main(["prog", "search-codebase", "q", "--limit", "lots",
                         "--project", self._checkout()]),
            2,
        )

    def test_a_non_numeric_depth_is_a_usage_error(self):
        self._patch_root()
        self.assertEqual(
            facade.main(["prog", "trace-codebase-calls", "Foo", "--depth", "deep",
                         "--project", self._checkout()]),
            2,
        )

    def test_every_documented_verb_is_in_the_table(self):
        self.assertEqual(
            set(facade.VERBS),
            {
                "reindex-codebase",
                "search-codebase",
                "read-codebase-symbol",
                "trace-codebase-calls",
                "report-codebase-status",
                "detect-codebase-changes",
                "summarize-codebase-architecture",
                "query-codebase-graph",
            },
        )


if __name__ == "__main__":
    unittest.main()
