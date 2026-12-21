#!/usr/bin/env python3
"""Unit tests for search-memories.py.

Tests core logic without requiring a real QMD index: YAML frontmatter
stripping, output formatting, devbot root resolution, and argument handling.

Usage:
    python3 -m pytest test_search_memories.py -v
    python3 test_search_memories.py          # runs via unittest
"""

import importlib.util
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
from unittest.mock import patch, MagicMock

# Import search-memories.py (hyphenated filename) via importlib
_MODULE_PATH = Path(__file__).resolve().parent / "search-memories.py"
_spec = importlib.util.spec_from_file_location("search_memories", _MODULE_PATH)
assert _spec is not None, f"Could not load spec for {_MODULE_PATH}"
assert _spec.loader is not None, f"No loader for {_MODULE_PATH}"
_search_memories = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_search_memories)

find_devbot_root = _search_memories.find_devbot_root
strip_yaml_frontmatter = _search_memories.strip_yaml_frontmatter
format_markdown = _search_memories.format_markdown
format_json = _search_memories.format_json
format_snippets = _search_memories.format_snippets
snippet_from_body = _search_memories.snippet_from_body
resolve_collection = _search_memories.resolve_collection
search_qmd = _search_memories.search_qmd


# ---------------------------------------------------------------------------
# strip_yaml_frontmatter
# ---------------------------------------------------------------------------


class TestStripYamlFrontmatter(unittest.TestCase):
    def test_no_frontmatter(self):
        content = "# Just a heading\n\nSome text."
        self.assertEqual(strip_yaml_frontmatter(content), content)

    def test_frontmatter_at_start(self):
        content = "---\ntitle: Test\ndate: 2024-01-01\n---\n\n# Heading\n\nBody text."
        result = strip_yaml_frontmatter(content)
        self.assertNotIn("---", result)
        self.assertIn("# Heading", result)
        self.assertIn("Body text.", result)

    def test_frontmatter_only(self):
        content = "---\ntitle: Only Frontmatter\n---\n"
        result = strip_yaml_frontmatter(content)
        self.assertEqual(result, "")

    def test_frontmatter_with_empty_lines_after(self):
        content = "---\ntitle: Test\n---\n\n\n\nContent here."
        result = strip_yaml_frontmatter(content)
        self.assertIn("Content here.", result)

    def test_triple_dash_in_body_not_frontmatter(self):
        """Content with --- in body but not as frontmatter delimiters."""
        content = "Not frontmatter\n---\nSome divider\n---\nMore text."
        result = strip_yaml_frontmatter(content)
        self.assertEqual(result, content)

    def test_double_dash_not_frontmatter(self):
        content = "--\ntitle: not yaml\n--\n\nBody"
        result = strip_yaml_frontmatter(content)
        self.assertEqual(result, content)

    def test_frontmatter_with_tags(self):
        content = "---\ntags: [bootstrap, session, memory]\ndescription: Memory skill guide\n---\n\n# Memory Skill\n\nContent."
        result = strip_yaml_frontmatter(content)
        self.assertIn("# Memory Skill", result)
        self.assertNotIn("tags:", result)

    def test_empty_string(self):
        self.assertEqual(strip_yaml_frontmatter(""), "")

    def test_only_opening_dashes(self):
        """Content starting with --- but no closing ---."""
        content = "---\npartial frontmatter\nNo closing delimiter."
        result = strip_yaml_frontmatter(content)
        # Should return as-is because no closing ---
        self.assertEqual(result, content)


# ---------------------------------------------------------------------------
# format_markdown / format_json
# ---------------------------------------------------------------------------


class TestOutputFormatting(unittest.TestCase):
    def test_format_markdown_empty(self):
        result = format_markdown([])
        self.assertIn("_No memory vault matches found._", result)

    def test_format_markdown_with__body(self):
        """When _body is already attached, no fetch needed."""
        results = [
            {"file": "qmd://notes/test1.md", "_body": "## Test Note\n\nHello world."},
            {"file": "qmd://notes/test2.md", "_body": "## Another Note\n\nMore content."},
        ]
        output = format_markdown(results)
        self.assertIn("## Test Note", output)
        self.assertIn("Hello world.", output)
        self.assertIn("## Another Note", output)
        self.assertIn("More content.", output)
        self.assertIn("---", output)  # separator between entries

    def test_format_markdown_annotates_source_file(self):
        """Each note is annotated with its source file (provenance)."""
        results = [{"file": "qmd://notes/test1.md", "_body": "Body."}]
        output = format_markdown(results)
        self.assertIn("_File: `qmd://notes/test1.md`_", output)

    def test_format_markdown_missing_body_is_engine_neutral(self):
        """Formatters never fetch bodies themselves — main() attaches _body via
        the engine dispatch. A body-less result renders an error line WITHOUT
        calling the qmd fetch (regression guard: the old qmd-only fallback
        would break under the mdctx engine)."""
        with patch.object(
            _search_memories,
            "fetch_file_body",
            side_effect=AssertionError("formatters must not fetch bodies"),
        ):
            results = [{"file": "some/path.md"}]
            output = format_markdown(results)
            self.assertIn("_Error reading file", output)
            self.assertIn("body not fetched", output)

    # -- snippets -----------------------------------------------------------
    # The default response shape: a long note must not arrive whole.

    def test_format_snippets_empty_names_the_absence(self):
        result = format_snippets([], ["billing"])
        self.assertIn("_No memory vault matches found._", result)

    def test_format_snippets_empty_carries_the_stale_note(self):
        result = format_snippets([], ["billing"], note="index may be stale (x)")
        self.assertIn("index may be stale", result)

    def test_format_snippets_reports_path_title_and_excerpt(self):
        body = (
            "# Worktree trap\n\n"
            "The shared container runs the main checkout.\n"
            "That is the trap.\n\n"
            "An unrelated trailing paragraph that must not be included.\n"
        )
        results = [
            {
                "file": "/vault/latent/20261101-thing.md",
                "title": "Worktree trap",
                "score": 2.5,
                "_body": body,
            }
        ]
        output = format_snippets(results, ["container"])
        self.assertIn("### Worktree trap", output)
        self.assertIn("`/vault/latent/20261101-thing.md`", output)
        self.assertIn("score 2.50", output)
        self.assertIn("shared container runs the main checkout", output)
        # One line of context each side of the match — no trailing paragraph.
        self.assertNotIn("unrelated trailing paragraph", output)

    def test_format_snippets_never_emits_a_whole_long_body(self):
        long_body = "filler line that should not be repeated\n" * 400
        results = [{"file": "/v/long.md", "_body": long_body}]
        output = format_snippets(results, ["nothing-matches"])
        self.assertLess(len(output), _search_memories._SNIPPET_CHARS + 500)

    def test_format_snippets_stops_at_the_total_budget(self):
        results = [
            {"file": f"/v/{i}.md", "_body": "x" * 600, "title": f"n{i}"}
            for i in range(40)
        ]
        output = format_snippets(results, ["x"])
        # The stated bound covers the whole response, footer included.
        self.assertLessEqual(len(output), _search_memories._SNIPPET_TOTAL_CHARS)
        self.assertIn("more match(es) not shown", output)

    def test_format_snippets_marks_them_as_snippets(self):
        results = [{"file": "/v/a.md", "_body": "body text"}]
        self.assertIn("--full", format_snippets(results, ["body"]))

    def test_snippet_from_body_prefers_the_matching_line(self):
        body = "alpha line\nbeta line with needle\ngamma line"
        self.assertEqual(
            snippet_from_body(body, ["needle"]), "alpha line beta line with needle gamma line"
        )

    def test_snippet_from_body_falls_back_to_the_opening_lines(self):
        body = "# Title\n\nfirst prose\nsecond prose\nthird prose\nfourth"
        self.assertEqual(snippet_from_body(body, ["absent"]), "# Title first prose second prose")

    def test_snippet_from_body_empty(self):
        self.assertEqual(snippet_from_body("", ["x"]), "")

    def test_format_json_snippet_mode_omits_the_body(self):
        results = [
            {
                "file": "/v/a.md",
                "title": "T",
                "score": 1.5,
                "_body": "whole body",
                "_snippet": "the excerpt",
            }
        ]
        payload = format_json(results, full=False)
        self.assertEqual(payload["memories"][0]["snippet"], "the excerpt")
        self.assertNotIn("body", payload["memories"][0])

    def test_format_json_empty(self):
        result = format_json([])
        self.assertEqual(result, {"memories": []})

    def test_format_json_with__body(self):
        results = [
            {"file": "qmd://notes/a.md", "_body": "Content A"},
            {"file": "qmd://notes/b.md", "_body": "Content B"},
        ]
        result = format_json(results)
        self.assertEqual(
            result,
            {
                "memories": [
                    {"file": "qmd://notes/a.md", "body": "Content A"},
                    {"file": "qmd://notes/b.md", "body": "Content B"},
                ]
            },
        )


# ---------------------------------------------------------------------------
# find_devbot_root
# ---------------------------------------------------------------------------


class TestFindDevbotRoot(unittest.TestCase):
    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.root = Path(self.tmpdir.name)

    def tearDown(self):
        self.tmpdir.cleanup()

    def test_finds_root_by_src_agentic_memory(self):
        """When src/agentic/memory exists, returns that parent."""
        modules_dir = self.root / "src" / "agentic" / "memory"
        modules_dir.mkdir(parents=True)

        # Start from deep inside a tool dir
        start = self.root / "src" / "agentic" / "memory" / "tools" / "search-memories"
        start.mkdir(parents=True)

        result = find_devbot_root(start)
        self.assertEqual(result.resolve(), self.root.resolve())

    def test_falls_back_to_start_when_not_found(self):
        """When src/agentic/modules doesn't exist, returns start.resolve()."""
        start = self.root / "some" / "random" / "dir"
        start.mkdir(parents=True)

        result = find_devbot_root(start)
        self.assertEqual(result, start.resolve())

    def test_walks_up_to_10_levels(self):
        """Walk up from deeply nested directory."""
        modules_dir = self.root / "src" / "agentic" / "memory"
        modules_dir.mkdir(parents=True)

        # 8 levels deep
        start = self.root / "a" / "b" / "c" / "d" / "e" / "f" / "g" / "h"
        start.mkdir(parents=True)

        result = find_devbot_root(start)
        self.assertEqual(result.resolve(), self.root.resolve())

    def test_walks_up_exactly_10_and_stops(self):
        """After 10 levels, falls back to start even if root exists further up."""
        # Create root at level 12, start at level 0 — won't find it
        modules_dir = self.root / "a" / "b" / "c" / "d" / "e" / "f" / "g" / "h" / "i" / "j" / "k"
        real_root = modules_dir.parent  # has src/agentic/memory 11 levels up from start
        (real_root / "src" / "agentic" / "memory").mkdir(parents=True)

        start = self.root
        result = find_devbot_root(start)
        # Should walk up 10 levels but not reach real_root (11 levels up)
        self.assertEqual(result, start.resolve())


# ---------------------------------------------------------------------------
# resolve_collection
# ---------------------------------------------------------------------------


class TestResolveCollection(unittest.TestCase):
    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.root = Path(self.tmpdir.name)

    def tearDown(self):
        self.tmpdir.cleanup()

    def test_reads_from_devbot_project_jsonc(self):
        cfg = self.root / ".devbot.project.jsonc"
        cfg.write_text('{"project_name": "my-cool-project"}')

        result = resolve_collection(self.root)
        self.assertEqual(result, "my-cool-project")

    def test_strips_jsonc_comments(self):
        cfg = self.root / ".devbot.project.jsonc"
        cfg.write_text("""{
            // This is a comment
            "project_name": "commented-project"
        }""")

        result = resolve_collection(self.root)
        self.assertEqual(result, "commented-project")

    def test_falls_back_to_dir_basename_when_file_missing(self):
        # Mirrors qmd/init.sh: PROJECT_NAME="${PROJECT_NAME:-$(basename "$PROJECT_DIR")}"
        result = resolve_collection(self.root)
        self.assertEqual(result, self.root.name)

    def test_falls_back_when_file_is_invalid_json(self):
        cfg = self.root / ".devbot.project.jsonc"
        cfg.write_text("not valid json {{{")

        result = resolve_collection(self.root)
        self.assertEqual(result, self.root.name)

    def test_falls_back_when_no_project_name_key(self):
        # Regression (audit-32/33): a .devbot.project.jsonc without project_name
        # must resolve to the project dir basename — the collection qmd/init.sh
        # actually registers — not a hardcoded "devbot" collection that never
        # exists ("Collection not found: devbot").
        cfg = self.root / ".devbot.project.jsonc"
        cfg.write_text('{"harness": "opencode", "modules": {}}')

        result = resolve_collection(self.root)
        self.assertEqual(result, self.root.name)

    def test_falls_back_when_project_name_empty(self):
        # qmd/init.sh treats an empty project_name as missing ("${VAR:-fallback}");
        # resolve_collection must agree, not return "" (which would break qmd -c "").
        cfg = self.root / ".devbot.project.jsonc"
        cfg.write_text('{"project_name": ""}')

        result = resolve_collection(self.root)
        self.assertEqual(result, self.root.name)


# ---------------------------------------------------------------------------
# search_qmd (mock qmd CLI)
# ---------------------------------------------------------------------------


class TestSearchQmd(unittest.TestCase):
    def test_merges_and_deduplicates_results(self):
        """Results from multiple queries are merged and deduplicated by file URI."""
        mock_stdout_1 = json.dumps({
            "results": [
                {"docid": "1", "score": 0.9, "file": "qmd://notes/a.md", "title": "A", "snippet": "..."},
                {"docid": "2", "score": 0.7, "file": "qmd://notes/b.md", "title": "B", "snippet": "..."},
            ]
        })
        mock_stdout_2 = json.dumps({
            "results": [
                {"docid": "2", "score": 0.8, "file": "qmd://notes/b.md", "title": "B", "snippet": "dup"},
                {"docid": "3", "score": 0.5, "file": "qmd://notes/c.md", "title": "C", "snippet": "..."},
            ]
        })

        with patch.object(_search_memories, "run_qmd_cli") as mock_run:
            mock_run.side_effect = [
                (mock_stdout_1, None),
                (mock_stdout_2, None),
                (mock_stdout_1, None),  # global collection for query 1
                (mock_stdout_2, None),  # global collection for query 2
            ]
            results, err = search_qmd(["q1", "q2"], "test-collection", 10)

        self.assertIsNone(err)
        # Should have 3 unique files: a, b, c (b was deduplicated)
        files = [r["file"] for r in results]
        self.assertEqual(len(files), 3)
        self.assertIn("qmd://notes/a.md", files)
        self.assertIn("qmd://notes/b.md", files)
        self.assertIn("qmd://notes/c.md", files)

    def test_sorts_by_score_descending(self):
        """Results sorted by score, highest first."""
        mock_stdout = json.dumps({
            "results": [
                {"docid": "1", "score": 0.3, "file": "qmd://low.md", "title": "L", "snippet": "..."},
                {"docid": "2", "score": 0.9, "file": "qmd://high.md", "title": "H", "snippet": "..."},
                {"docid": "3", "score": 0.6, "file": "qmd://mid.md", "title": "M", "snippet": "..."},
            ]
        })

        with patch.object(_search_memories, "run_qmd_cli") as mock_run:
            mock_run.side_effect = [(mock_stdout, None), (mock_stdout, None)]
            results, _ = search_qmd(["q1"], "col", 10)

        scores = [r["score"] for r in results]
        self.assertEqual(scores, [0.9, 0.6, 0.3])

    def test_limits_to_max_results(self):
        """Results are capped at max_results."""
        mock_stdout = json.dumps({
            "results": [
                {"docid": str(i), "score": 1.0 - i * 0.1, "file": f"qmd://{i}.md", "title": f"T{i}", "snippet": "..."}
                for i in range(20)
            ]
        })

        with patch.object(_search_memories, "run_qmd_cli") as mock_run:
            mock_run.side_effect = [(mock_stdout, None), (mock_stdout, None)]
            results, _ = search_qmd(["q1"], "col", 5)

        self.assertEqual(len(results), 5)

    def test_handles_list_format(self):
        """QMD may return a list instead of dict with results key."""
        mock_stdout = json.dumps([
            {"docid": "1", "score": 0.5, "file": "qmd://x.md", "title": "X", "snippet": "..."},
        ])

        with patch.object(_search_memories, "run_qmd_cli") as mock_run:
            mock_run.side_effect = [(mock_stdout, None), (mock_stdout, None)]
            results, _ = search_qmd(["q1"], "col", 10)

        self.assertEqual(len(results), 1)
        self.assertEqual(results[0]["file"], "qmd://x.md")

    def test_returns_error_on_qmd_failure(self):
        with patch.object(_search_memories, "run_qmd_cli", return_value=(None, "qmd crashed")):
            results, err = search_qmd(["q1"], "col", 10)

        self.assertIsNone(results)
        self.assertIn("qmd crashed", err)

    def test_handles_invalid_json_output(self):
        with patch.object(_search_memories, "run_qmd_cli", return_value=("not json at all", None)):
            results, err = search_qmd(["q1"], "col", 10)

        self.assertIsNone(results)
        self.assertIn("Failed to parse qmd output", err)

    def test_skips_files_with_empty_uri(self):
        """Results with empty 'file' field are skipped."""
        mock_stdout = json.dumps({
            "results": [
                {"docid": "1", "score": 0.5, "file": "", "title": "E", "snippet": "..."},
                {"docid": "2", "score": 0.9, "file": "qmd://good.md", "title": "G", "snippet": "..."},
            ]
        })

        with patch.object(_search_memories, "run_qmd_cli") as mock_run:
            mock_run.side_effect = [(mock_stdout, None), (mock_stdout, None)]
            results, _ = search_qmd(["q1"], "col", 10)

        self.assertEqual(len(results), 1)
        self.assertEqual(results[0]["file"], "qmd://good.md")

    def test_always_searches_global_collection(self):
        """Even when a specific collection is given, global is also searched."""
        with patch.object(_search_memories, "run_qmd_cli") as mock_run:
            mock_run.return_value = ("[]", None)  # empty array
            search_qmd(["q1"], "myproject", 10)

        # One call per query, but the cmd should include both -c flags
        self.assertEqual(mock_run.call_count, 1)
        cmd = mock_run.call_args[0][0]
        self.assertIn("-c", cmd)
        self.assertIn("myproject", cmd)
        self.assertIn("dev-bot-global", cmd)

    def test_include_global_false_searches_one_collection_only(self):
        with patch.object(_search_memories, "run_qmd_cli", return_value=("[]", None)) as mock_run:
            search_qmd(["q1"], "col", 10, include_global=False)

        cmd = mock_run.call_args[0][0]
        self.assertIn("col", cmd)
        self.assertNotIn("dev-bot-global", cmd)

    def test_uses_bm25_keyword_search(self):
        """search-memories uses `qmd search` (BM25) — not the GPU/LLM semantic route."""
        with patch.object(_search_memories, "run_qmd_cli", return_value=("[]", None)) as mock_run:
            search_qmd(["q1"], "col", 10)

        cmd = mock_run.call_args[0][0]
        self.assertEqual(cmd[0], "search")

    def test_degrades_to_project_only_when_global_collection_missing(self):
        """audit-01 (macOS host) FAIL: on a project whose dev-bot-global
        collection was never registered, the combined call errors and used to
        fail EVERY query. It must retry without the global flag and return
        project results."""
        project_out = json.dumps(
            {"results": [{"docid": "1", "score": 0.8, "file": "qmd://col/a.md", "title": "A", "snippet": ""}]}
        )
        with patch.object(
            _search_memories,
            "run_qmd_cli",
            side_effect=[
                (None, "Collection not found: dev-bot-global"),  # combined call fails
                (project_out, None),  # retry project-only succeeds
            ],
        ) as mock_run:
            results, err = search_qmd(["q1"], "col", 10)

        self.assertIsNone(err)
        self.assertEqual(len(results), 1)
        self.assertEqual(results[0]["file"], "qmd://col/a.md")
        # Exactly two calls: the failing combined one, then the project-only retry.
        self.assertEqual(mock_run.call_count, 2)
        retry_cmd = mock_run.call_args_list[1].args[0]
        self.assertIn("col", retry_cmd)
        self.assertNotIn("dev-bot-global", retry_cmd)


# ---------------------------------------------------------------------------
# _qmd_env
# ---------------------------------------------------------------------------


class TestQmdEnv(unittest.TestCase):
    def test_strips_xdg_cache_home(self):
        """XDG_CACHE_HOME is removed so prod searches the default qmd index."""
        with patch.dict(os.environ, {"XDG_CACHE_HOME": "/tmp/somewhere"}):
            env = _search_memories._qmd_env()
        self.assertNotIn("XDG_CACHE_HOME", env)

    def test_override_forwards_isolated_index(self):
        """SEARCH_MEMORIES_XDG_CACHE_HOME is forwarded as XDG_CACHE_HOME (test isolation)."""
        with patch.dict(
            os.environ,
            {"XDG_CACHE_HOME": "/tmp/prod", "SEARCH_MEMORIES_XDG_CACHE_HOME": "/tmp/isolated"},
        ):
            env = _search_memories._qmd_env()
        self.assertEqual(env.get("XDG_CACHE_HOME"), "/tmp/isolated")


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# Dual-store default contract (audit-46 §4 / D)
# ---------------------------------------------------------------------------
# Memory search must ALWAYS cover BOTH the resolved project collection and the
# shared dev-bot-global store, whether triggered via the devbot-tools MCP tool
# or the CLI wrapper. qmd's own default scope already includes all registered
# collections (none set includeByDefault:false), but search-memories forces the
# pair explicitly so the contract cannot drift.


class TestDualStoreDefaultContract(unittest.TestCase):
    def _search(self, query, collection, max_results=5):
        seen = {}

        def fake_run(cmd):
            seen["cmd"] = list(cmd)
            return "[]", None

        with patch.object(_search_memories, "run_qmd_cli", side_effect=fake_run):
            results, err = search_qmd([query], collection, max_results)
        self.assertIsNone(err)
        return seen["cmd"]

    def test_default_project_collection_always_searches_global_too(self):
        cmd = self._search("some marker", "myproj", 10)
        self.assertIn("myproj", cmd)
        self.assertIn("dev-bot-global", cmd)
        # global is appended after the project -c
        self.assertLess(cmd.index("myproj"), cmd.index("dev-bot-global"))

    def test_explicit_collection_still_adds_global(self):
        cmd = self._search("probe", "custom", 5)
        self.assertIn("custom", cmd)
        self.assertIn("dev-bot-global", cmd)


# ---------------------------------------------------------------------------
# resolve_provider (memory_search_provider engine selection)
# ---------------------------------------------------------------------------
# The memory-search engine is chosen by the global-only key
# memory_search_provider (absent => md-search). SEARCH_MEMORIES_PROVIDER env
# overrides for hermetic tests (mirrors SEARCH_MEMORIES_XDG_CACHE_HOME).


class TestResolveProvider(unittest.TestCase):
    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.root = Path(self.tmpdir.name)

    def tearDown(self):
        self.tmpdir.cleanup()

    def _make_sandbox(self, config_text=None):
        """Sandbox devbot root with the real read_jsonc.py reader + optional
        .devbot.global.jsonc (the config branch reads via read_jsonc.py)."""
        shared = self.root / "src" / "_shared"
        shared.mkdir(parents=True)
        # The real reader lives at the repo root (unpatched module DEVBOT_ROOT).
        real_reader = _search_memories.DEVBOT_ROOT / "src" / "_shared" / "read_jsonc.py"
        shutil.copy(str(real_reader), str(shared / "read_jsonc.py"))
        if config_text is not None:
            (self.root / ".devbot.global.jsonc").write_text(config_text)
        return patch.object(_search_memories, "DEVBOT_ROOT", self.root)

    def test_defaults_to_md_search_when_no_override_and_no_config(self):
        with patch.dict(os.environ, {}, clear=False):
            with self._make_sandbox():
                self.assertEqual(_search_memories.resolve_provider(), "md-search")

    def test_env_override_wins(self):
        with patch.dict(os.environ, {"SEARCH_MEMORIES_PROVIDER": "qmd"}):
            with self._make_sandbox('{"memory_search_provider": "mdctx"}'):
                self.assertEqual(_search_memories.resolve_provider(), "qmd")

    def test_devbot_env_override_wins_over_config(self):
        # The bash lifecycle exports the DEVBOT_ spelling; both resolvers must
        # read the same variable and precedence.
        with patch.dict(
            os.environ,
            {"DEVBOT_MEMORY_SEARCH_PROVIDER": "mdctx", "SEARCH_MEMORIES_PROVIDER": "qmd"},
        ):
            with self._make_sandbox('{"memory_search_provider": "md-search"}'):
                self.assertEqual(_search_memories.resolve_provider(), "mdctx")

    def test_reads_memory_search_provider_from_global_config(self):
        with patch.dict(os.environ, {}, clear=False):
            with self._make_sandbox('{"memory_search_provider": "qmd"}'):
                self.assertEqual(_search_memories.resolve_provider(), "qmd")

    def test_passes_through_md_search(self):
        with patch.dict(os.environ, {}, clear=False):
            with self._make_sandbox('{"memory_search_provider": "md-search"}'):
                self.assertEqual(_search_memories.resolve_provider(), "md-search")

    def test_defaults_to_md_search_for_invalid_config_value(self):
        with patch.dict(os.environ, {}, clear=False):
            with self._make_sandbox('{"memory_search_provider": "bogus"}'):
                self.assertEqual(_search_memories.resolve_provider(), "md-search")

    def test_defaults_to_md_search_for_jsonc_config_with_comments(self):
        # read_jsonc.py strips comments; the scalar must still resolve.
        with patch.dict(os.environ, {}, clear=False):
            with self._make_sandbox('{\n  // engine selection\n  "memory_search_provider": "qmd"\n}'):
                self.assertEqual(_search_memories.resolve_provider(), "qmd")


# ---------------------------------------------------------------------------
# resolve_mdctx_indexes (mdctx root + index pairs)
# ---------------------------------------------------------------------------


class TestResolveMdctxIndexes(unittest.TestCase):
    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.root = Path(self.tmpdir.name)
        # sandbox devbot root: storage/global-memories (the docs root) +
        # storage/.mdctx (the global index home)
        (self.root / "storage" / "global-memories").mkdir(parents=True)
        (self.root / "storage" / ".mdctx").mkdir(parents=True)

    def tearDown(self):
        self.tmpdir.cleanup()

    def test_returns_project_and_global_index_pairs(self):
        project_index = self.root / "storage" / ".mdctx" / "projects" / f"{self.root.name}.json"
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root):
            pairs = _search_memories.resolve_mdctx_indexes(self.root)
        files = [str(idx) for _, idx in pairs]
        self.assertIn(str(project_index), files)
        self.assertIn(str(self.root / "storage" / ".mdctx" / "context-index.json"), files)
        # global pair roots at storage/global-memories
        global_pair = next(p for p in pairs if p[1] == self.root / "storage" / ".mdctx" / "context-index.json")
        self.assertEqual(str(global_pair[0]), str(self.root / "storage" / "global-memories"))
        # project pair roots at the latent corpus, never the whole memory tree
        project_pair = next(p for p in pairs if p[1] == project_index)
        self.assertEqual(
            str(project_pair[0]), str(self.root / ".agents" / "memory" / "latent")
        )


class TestBuiltinCollections(unittest.TestCase):
    def test_project_fallback_roots_at_the_latent_corpus(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            with patch.object(_search_memories, "DEVBOT_ROOT", root):
                entries = _search_memories._builtin_collections(root)
        project = next(e for e in entries if e["key"] == "project")
        self.assertEqual(
            project["path"], str(root / ".agents" / "memory" / "latent")
        )

    def test_fallback_index_paths_follow_the_provider(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            with patch.object(_search_memories, "DEVBOT_ROOT", root), \
                 patch.object(_search_memories, "resolve_provider", return_value="md-search"):
                entries = _search_memories._builtin_collections(root)
            project = next(e for e in entries if e["key"] == "project")
            glob = next(e for e in entries if e["key"] == "global")
            self.assertEqual(
                project["index"],
                str(root / "storage" / ".md-search" / "projects" / f"{root.name}.db"),
            )
            self.assertEqual(
                glob["index"], str(root / "storage" / ".md-search" / "index.db")
            )


# ---------------------------------------------------------------------------
# search_md_search (mock md-search CLI)
# ---------------------------------------------------------------------------


class TestSearchMdSearch(unittest.TestCase):
    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.root = Path(self.tmpdir.name)
        self.latent = self.root / ".agents" / "memory" / "latent"
        self.latent.mkdir(parents=True)
        self.global_dir = self.root / "storage" / "global-memories"
        self.global_dir.mkdir(parents=True)
        (self.latent / "note.md").write_text("# Note\nbody\n")
        (self.global_dir / "global.md").write_text("# Global\nbody\n")
        self.project_index = (
            self.root / "storage" / ".md-search" / "projects" / f"{self.root.name}.db"
        )
        self.project_index.parent.mkdir(parents=True)
        self.project_index.write_bytes(b"SQLite format 3\x00")
        (self.root / "storage" / ".md-search" / "index.db").write_bytes(
            b"SQLite format 3\x00"
        )

    def tearDown(self):
        self.tmpdir.cleanup()

    def _response(self, entries):
        return json.dumps({"query": "q", "count": len(entries), "results": entries})

    def test_result_rows_are_mapped_to_absolute_paths(self):
        responses = [
            self._response([{"file": "note.md", "score": 0.9}]),
            self._response([{"file": "global.md", "score": 0.8}]),
        ]
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root), \
             patch.object(_search_memories, "run_md_search_cli", side_effect=[(r, None) for r in responses]) as mock_run:
            results, err = _search_memories.search_md_search(["q"], self.root, 5)
        self.assertIsNone(err)
        files = [r["file"] for r in results]
        self.assertEqual(files[0], str((self.latent / "note.md").resolve()))
        self.assertIn(str((self.global_dir / "global.md").resolve()), files)
        # indexed by --db-path, reranked, limited, JSON output via -o json
        cmd = mock_run.call_args_list[0][0][0]
        self.assertIn("-o", cmd)
        self.assertEqual(cmd[cmd.index("-o") + 1], "json")
        self.assertIn("-k", cmd)
        self.assertIn("-l", cmd)
        self.assertGreaterEqual(
            int(cmd[cmd.index("-k") + 1]), int(cmd[cmd.index("-l") + 1])
        )
        self.assertGreater(int(cmd[cmd.index("-k") + 1]), 5)
        self.assertIn("--rerank", cmd)
        self.assertIn("--db-path", cmd)
        self.assertIn(str(self.project_index), cmd)

    def test_missing_indexes_report_a_clear_error(self):
        self.project_index.unlink()
        (self.root / "storage" / ".md-search" / "index.db").unlink()
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root):
            results, err = _search_memories.search_md_search(["q"], self.root, 5)
        self.assertIsNone(results)
        self.assertIn("md-search index not found", err)

    def test_engine_failure_is_returned(self):
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root), \
             patch.object(_search_memories, "run_md_search_cli", return_value=(None, "md-search crashed")):
            results, err = _search_memories.search_md_search(["q"], self.root, 5)
        self.assertIsNone(results)
        self.assertIn("md-search crashed", err)

    def test_error_payload_is_returned(self):
        payload = json.dumps({"error": "index corrupted"})
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root), \
             patch.object(_search_memories, "run_md_search_cli", return_value=(payload, None)):
            results, err = _search_memories.search_md_search(["q"], self.root, 5)
        self.assertIsNone(results)
        self.assertIn("index corrupted", err)

    def test_unparseable_output_is_reported(self):
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root), \
             patch.object(_search_memories, "run_md_search_cli", return_value=("not json", None)):
            results, err = _search_memories.search_md_search(["q"], self.root, 5)
        self.assertIsNone(results)
        self.assertIn("Failed to parse md-search output", err)

    def test_project_hits_rank_before_global(self):
        global_hits = [{"file": "global.md", "score": 0.99}]
        project_hits = [{"file": "note.md", "score": 0.4}]
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root), \
             patch.object(
                 _search_memories,
                 "run_md_search_cli",
                 side_effect=[(self._response(project_hits), None), (self._response(global_hits), None)],
             ):
            results, err = _search_memories.search_md_search(["q"], self.root, 5)
        self.assertIsNone(err)
        self.assertTrue(results[0]["file"].endswith("note.md"))

    def test_reranked_order_is_preserved_over_stale_scores(self):
        # md-search reranking reorders rows but leaves the embedding score
        # untouched; the engine's order is authoritative.
        (self.latent / "other.md").write_text("# Other\nbody\n")
        (self.root / "storage" / ".md-search" / "index.db").unlink()
        reranked = self._response(
            [
                {"file": "note.md", "score": 0.2},
                {"file": "other.md", "score": 0.9},
            ]
        )
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root), \
             patch.object(_search_memories, "run_md_search_cli", return_value=(reranked, None)):
            results, err = _search_memories.search_md_search(["q"], self.root, 2)
        self.assertIsNone(err)
        self.assertTrue(results[0]["file"].endswith("note.md"))
        self.assertTrue(results[1]["file"].endswith("other.md"))


# ---------------------------------------------------------------------------
# search_mdctx (mock mdctx CLI)
# ---------------------------------------------------------------------------


class TestSearchMdctx(unittest.TestCase):
    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.root = Path(self.tmpdir.name)
        # Latent + global docs roots with real files, and existing indexes so
        # the "not built yet" guard passes.
        self.memory = self.root / ".agents" / "memory"
        self.latent = self.memory / "latent"
        self.latent.mkdir(parents=True)
        (self.latent / "a.md").write_text("# A\n\ncontent a zorblatt-fenwick-nine")
        self.global_dir = self.root / "storage" / "global-memories"
        self.global_dir.mkdir(parents=True)
        (self.root / "storage" / ".mdctx" / "projects").mkdir(parents=True)
        (self.global_dir / "g.md").write_text("# G\n\ncontent g")
        self.project_index = (
            self.root / "storage" / ".mdctx" / "projects" / f"{self.root.name}.json"
        )
        self.project_index.write_text('{"entries":{"latent/a.md":{}}}')
        (self.root / "storage" / ".mdctx" / "context-index.json").write_text("{}")

    def tearDown(self):
        self.tmpdir.cleanup()

    @staticmethod
    def _hit(rel, score, title=""):
        return {"path": rel, "score": score, "title": title, "matchedKeywords": []}

    def test_projects_none_matches_single_project_read_set(self):
        # D9: omitting `projects` (non-polyrepo) is byte-identical to the
        # explicit single-project read set the old code used.
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root):
            with patch.object(_search_memories, "run_mdctx_cli", return_value=("[]", None)) as m_none:
                _search_memories.search_mdctx(["q"], self.root, 5)
            with patch.object(_search_memories, "run_mdctx_cli", return_value=("[]", None)) as m_list:
                _search_memories.search_mdctx(["q"], self.root, 5, projects=[self.root])
        self.assertEqual(
            [c.args[0] for c in m_none.call_args_list],
            [c.args[0] for c in m_list.call_args_list],
        )

    def test_merges_and_deduplicates_project_and_global_results(self):
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root):
            with patch.object(_search_memories, "run_mdctx_cli") as mock_run:
                mock_run.side_effect = [
                    (json.dumps([self._hit("latent/a.md", 0.9, "A")]), None),            # q1 project
                    (json.dumps([self._hit("g.md", 0.5, "G")]), None),            # q1 global
                    (json.dumps([self._hit("latent/a.md", 0.8, "A")]), None),            # q2 project (dup)
                    (json.dumps([self._hit("g.md", 0.4, "G")]), None),            # q2 global (dup)
                ]
                results, err = _search_memories.search_mdctx(["q1", "q2"], self.root, 10)

        self.assertIsNone(err)
        self.assertEqual(len(results), 2)  # deduped across queries + stores
        files = [r["file"] for r in results]
        self.assertIn(str((self.latent / "a.md").resolve()), files)
        self.assertIn(str((self.global_dir / "g.md").resolve()), files)
        # sorted by score desc
        self.assertGreaterEqual(results[0]["score"], results[1]["score"])

    def test_searches_both_indexes_per_query(self):
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root):
            with patch.object(_search_memories, "run_mdctx_cli", return_value=("[]", None)) as mock_run:
                _, err = _search_memories.search_mdctx(["q1"], self.root, 5)

        self.assertIsNone(err)
        self.assertEqual(mock_run.call_count, 2)  # project + global
        cmds = [c.args[0] for c in mock_run.call_args_list]
        index_flags = [cmd[cmd.index("-i") + 1] for cmd in cmds]
        self.assertIn(str(self.project_index), index_flags)
        self.assertIn(str(self.root / "storage" / ".mdctx" / "context-index.json"), index_flags)

    def test_limits_to_max_results(self):
        many = [self._hit(f"latent/f{i}.md", 1.0 - i * 0.01, f"T{i}") for i in range(15)]
        for i in range(15):
            (self.latent / f"f{i}.md").write_text(f"# F{i}\n")
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root):
            with patch.object(_search_memories, "run_mdctx_cli", return_value=(json.dumps(many), None)):
                results, err = _search_memories.search_mdctx(["q1"], self.root, 5)

        self.assertIsNone(err)
        self.assertEqual(len(results), 5)

    def test_friendly_error_when_no_index_built(self):
        self.project_index.unlink()
        (self.root / "storage" / ".mdctx" / "context-index.json").unlink()
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root):
            results, err = _search_memories.search_mdctx(["q1"], self.root, 5)

        self.assertIsNone(results)
        self.assertIn("reinit", err)

    def test_returns_error_on_mdctx_failure(self):
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root):
            with patch.object(_search_memories, "run_mdctx_cli", return_value=(None, "mdctx crashed")):
                results, err = _search_memories.search_mdctx(["q1"], self.root, 5)

        self.assertIsNone(results)
        self.assertIn("mdctx crashed", err)

    def test_handles_invalid_json_output(self):
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root):
            with patch.object(_search_memories, "run_mdctx_cli", return_value=("not json", None)):
                results, err = _search_memories.search_mdctx(["q1"], self.root, 5)

        self.assertIsNone(results)
        self.assertIn("Failed to parse mdctx output", err)

    def test_skips_results_with_empty_path(self):
        # Project store carries the empty-path hit + a real one; global store
        # is empty — the empty path must be dropped and a.md kept exactly once.
        project_out = json.dumps([{"path": "", "score": 9.0}, self._hit("latent/a.md", 0.5)])
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root):
            with patch.object(
                _search_memories,
                "run_mdctx_cli",
                side_effect=[(project_out, None), ("[]", None)],
            ):
                results, err = _search_memories.search_mdctx(["q1"], self.root, 5)

        self.assertIsNone(err)
        self.assertEqual(len(results), 1)
        self.assertEqual(results[0]["title"], "")  # the empty-path hit was skipped

    def test_skips_hits_whose_file_no_longer_exists(self):
        # audit-80 N3: a note deleted from disk still surfaces via the stale
        # index until the next prune; it must not render as a dangling
        # "body not fetched" result.
        project_out = json.dumps([self._hit("latent/gone.md", 9.0), self._hit("latent/a.md", 0.5, "A")])
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root):
            with patch.object(
                _search_memories,
                "run_mdctx_cli",
                side_effect=[(project_out, None), ("[]", None)],
            ):
                results, err = _search_memories.search_mdctx(["q1"], self.root, 5)

        self.assertIsNone(err)
        self.assertEqual(len(results), 1)
        self.assertIn("a.md", results[0]["file"])

    def test_project_store_hits_rank_above_higher_scoring_global_hits(self):
        # audit-51 §5 NOTE: the global store (many files) outranks a small
        # project vault on fuzzy queries, burying the project note below the
        # window. Merge is project-first: the project hit must rank above the
        # higher raw-scoring global hit even without a boost.
        project_out = json.dumps([self._hit("latent/a.md", 0.6, "A")])  # project
        global_out = json.dumps([self._hit("g.md", 9.0, "G")])  # global (much higher raw)
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root):
            with patch.object(
                _search_memories,
                "run_mdctx_cli",
                side_effect=[(project_out, None), (global_out, None)],
            ):
                results, err = _search_memories.search_mdctx(["q1"], self.root, 5)

        self.assertIsNone(err)
        self.assertEqual(len(results), 2)
        # Project hit ranks first despite the lower raw score.
        self.assertEqual(results[0]["file"], str((self.latent / "a.md").resolve()))
        self.assertEqual(results[1]["file"], str((self.global_dir / "g.md").resolve()))

    def test_small_project_vault_hit_not_buried_by_global_partials(self):
        # audit-53 FAIL-1 repro: a 1-doc project vault whose full match scores
        # ~1.5 vs global partial matches at 5.7-6.0. The project hit must be
        # first at the default window (5), never silently missing.
        project_out = json.dumps([self._hit("latent/a.md", 1.482, "A")])  # full match
        global_out = json.dumps(
            [self._hit(f"g{i}.md", 5.7 + i * 0.1, f"G{i}") for i in range(5)]
        )
        for i in range(5):
            (self.global_dir / f"g{i}.md").write_text(f"# G{i}\n")
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root):
            with patch.object(
                _search_memories,
                "run_mdctx_cli",
                side_effect=[(project_out, None), (global_out, None)],
            ):
                results, err = _search_memories.search_mdctx(["q1"], self.root, 5)

        self.assertIsNone(err)
        self.assertEqual(len(results), 5)
        self.assertEqual(results[0]["file"], str((self.latent / "a.md").resolve()))
        # The global store fills the remaining slots.
        self.assertTrue(
            all(str(self.global_dir) in r["file"] for r in results[1:])
        )

    def test_exact_literal_falls_back_to_fulltext_scan(self):
        # audit-52/55/56 NOTE: mdctx keyword extraction drops exact literals
        # (dashed/numeric markers). When the keyword index returns nothing, the
        # full-text fallback must still surface the file that contains the term.
        with patch.object(_search_memories, "DEVBOT_ROOT", self.root):
            with patch.object(
                _search_memories,
                "run_mdctx_cli",
                return_value=("[]", None),  # keyword search: no matches
            ):
                results, err = _search_memories.search_mdctx(
                    ["zorblatt-fenwick-nine"], self.root, 5
                )

        self.assertIsNone(err)
        self.assertEqual(len(results), 1)
        self.assertEqual(results[0]["file"], str((self.latent / "a.md").resolve()))
        self.assertEqual(results[0]["score"], 0.0)


class TestStaleAndDriftNotes(unittest.TestCase):
    def test_format_markdown_appends_the_stale_note(self):
        text = _search_memories.format_markdown([], "index may be stale (rebuild-failed)")
        self.assertIn("No memory vault matches found — index may be stale (rebuild-failed).", text)

    def test_format_json_carries_the_stale_note_only_when_empty(self):
        payload = _search_memories.format_json([], "index may be stale (x)")
        self.assertEqual(payload["memories"], [])
        self.assertEqual(payload["note"], "index may be stale (x)")

        payload = _search_memories.format_json([{"file": "a.md", "_body": "x"}], "ignored")
        self.assertNotIn("note", payload)

    def test_current_head_reads_the_branch(self):
        with tempfile.TemporaryDirectory() as tmp:
            subprocess.run(["git", "-C", tmp, "init", "-q", "--initial-branch=main"], check=True)
            self.assertEqual(_search_memories.current_head(Path(tmp)), "main")

    def test_current_head_changes_when_the_branch_changes_at_the_same_sha(self):
        with tempfile.TemporaryDirectory() as tmp:
            subprocess.run(["git", "-C", tmp, "init", "-q", "--initial-branch=main"], check=True)
            subprocess.run(["git", "-C", tmp, "config", "user.email", "t@example.com"], check=True)
            subprocess.run(["git", "-C", tmp, "config", "user.name", "T"], check=True)
            subprocess.run(["git", "-C", tmp, "config", "commit.gpgsign", "false"], check=True)
            Path(tmp, "a.txt").write_text("a")
            subprocess.run(["git", "-C", tmp, "add", "a.txt"], check=True)
            subprocess.run(["git", "-C", tmp, "commit", "-qm", "init"], check=True)
            before = _search_memories.current_head(Path(tmp))
            subprocess.run(["git", "-C", tmp, "checkout", "-qb", "other"], check=True)
            after = _search_memories.current_head(Path(tmp))
        self.assertNotEqual(before, after)

    def test_current_head_is_none_outside_a_repo(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertIsNone(_search_memories.current_head(Path(tmp)))

    def test_main_warns_when_head_moves_during_the_search(self):
        err = io.StringIO()
        with patch.object(_search_memories, "resolve_provider", return_value="mdctx"), \
             patch.object(_search_memories, "resolve_session_polyrepo", return_value=None), \
             patch.object(_search_memories, "ensure_index_current", return_value=(True, "")), \
             patch.object(_search_memories, "current_head", side_effect=["main", "feature"]), \
             patch.object(_search_memories, "search_mdctx", return_value=([], None)), \
             patch.object(sys, "argv", ["search-memories", "--query", "q"]), \
             redirect_stderr(err), redirect_stdout(io.StringIO()):
            _search_memories.main()
        self.assertIn("HEAD moved from main to feature", err.getvalue())

# ---------------------------------------------------------------------------
# fetch_mdctx_body (direct disk read + frontmatter strip)
# ---------------------------------------------------------------------------


class TestFetchMdctxBody(unittest.TestCase):
    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.root = Path(self.tmpdir.name)

    def tearDown(self):
        self.tmpdir.cleanup()

    def test_reads_and_strips_frontmatter(self):
        f = self.root / "note.md"
        f.write_text("---\ntitle: Note\n---\n\n# Heading\n\nBody.")
        body, err = _search_memories.fetch_mdctx_body(str(f))
        self.assertIsNone(err)
        self.assertIn("# Heading", body)
        self.assertIn("Body.", body)
        self.assertNotIn("title:", body)

    def test_missing_file_returns_error(self):
        body, err = _search_memories.fetch_mdctx_body(str(self.root / "nope.md"))
        self.assertIsNone(body)
        self.assertIn("Error reading file", err)

    def test_prepends_supersession_notice_from_frontmatter(self):
        f = self.root / "note.md"
        f.write_text('---\nsuperseded_by: ["ADRs/new.md"]\n---\n\n## Old\n\nBody.')
        body, err = _search_memories.fetch_mdctx_body(str(f))
        self.assertIsNone(err)
        self.assertTrue(body.startswith("> **SUPERSEDED"))
        self.assertIn("ADRs/new.md", body)
        self.assertIn("## Old", body)


# ---------------------------------------------------------------------------
# supersession notice (superseded_by frontmatter -> body-visible warning)
# ---------------------------------------------------------------------------


class TestSupersessionNotice(unittest.TestCase):
    def test_inline_list(self):
        content = '---\ndate: 2026-01-01\nsuperseded_by: ["ADRs/new.md", "PDRs/other.md"]\n---\n\n## Old\n\nBody.'
        self.assertEqual(
            _search_memories.extract_superseded_by(content),
            ["ADRs/new.md", "PDRs/other.md"],
        )
        notice = _search_memories.supersession_notice(content)
        self.assertIn("SUPERSEDED", notice)
        self.assertIn("ADRs/new.md", notice)
        self.assertIn("PDRs/other.md", notice)

    def test_single_unquoted_value(self):
        content = "---\nsuperseded_by: ADRs/new.md\n---\n\nBody."
        self.assertEqual(
            _search_memories.extract_superseded_by(content), ["ADRs/new.md"]
        )

    def test_block_list(self):
        content = "---\nsuperseded_by:\n  - ADRs/new.md\n  - PDRs/other.md\n---\n\nBody."
        self.assertEqual(
            _search_memories.extract_superseded_by(content),
            ["ADRs/new.md", "PDRs/other.md"],
        )

    def test_absent_key_has_no_notice(self):
        content = "---\ndate: 2026-01-01\nkeywords: [a]\n---\n\nBody."
        self.assertEqual(_search_memories.extract_superseded_by(content), [])
        self.assertIsNone(_search_memories.supersession_notice(content))

    def test_no_frontmatter_has_no_notice(self):
        content = "# Heading\n\nsuperseded_by: not-frontmatter"
        self.assertEqual(_search_memories.extract_superseded_by(content), [])
        self.assertIsNone(_search_memories.supersession_notice(content))


class TestFetchFileBody(unittest.TestCase):
    def test_prepends_supersession_notice_from_frontmatter(self):
        raw = '---\nsuperseded_by: ["ADRs/new.md"]\n---\n\n## Old\n\nBody.'
        with patch.object(_search_memories, "run_qmd_cli", return_value=(raw, None)):
            body, err = _search_memories.fetch_file_body("qmd://x.md")
        self.assertIsNone(err)
        self.assertTrue(body.startswith("> **SUPERSEDED"))
        self.assertIn("ADRs/new.md", body)
        self.assertIn("## Old", body)

    def test_plain_file_is_unchanged(self):
        raw = "---\nkeywords: [a]\n---\n\n## Title\n\nBody."
        with patch.object(_search_memories, "run_qmd_cli", return_value=(raw, None)):
            body, err = _search_memories.fetch_file_body("qmd://x.md")
        self.assertIsNone(err)
        self.assertTrue(body.startswith("## Title"))


# ---------------------------------------------------------------------------
# main() engine dispatch
# ---------------------------------------------------------------------------


def _fake_proc(returncode=0, stdout="", stderr="", timeout=False):
    """A Popen stand-in: communicate() yields canned output, or times out."""
    proc = MagicMock()
    proc.pid = 4242
    proc.returncode = returncode
    if timeout:
        proc.communicate.side_effect = subprocess.TimeoutExpired(cmd="bash", timeout=1)
    else:
        proc.communicate.return_value = (stdout, stderr)
    return proc


class TestEnsureIndexCurrent(unittest.TestCase):
    """The query-time branch check delegates to the canonical engine script:
    no-op when the record is current, blocking rebuild when stale, fail-open on
    any error (a failed refresh never blocks the search)."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        os.environ.pop("SEARCH_MEMORIES_SKIP_INDEX_CHECK", None)
        self.addCleanup(os.environ.pop, "SEARCH_MEMORIES_SKIP_INDEX_CHECK", None)

    def test_env_override_skips_without_running_anything(self):
        os.environ["SEARCH_MEMORIES_SKIP_INDEX_CHECK"] = "1"
        with patch("subprocess.Popen") as run_mock:
            ok, detail = _search_memories.ensure_index_current(self.tmp, "mdctx")
        self.assertTrue(ok)
        self.assertEqual(detail, "skipped")
        run_mock.assert_not_called()

    def test_missing_engine_script_is_fail_open(self):
        missing = self.tmp / "nope.sh"
        with patch.object(_search_memories, "index_engine_script", return_value=missing):
            with patch("subprocess.Popen") as run_mock:
                ok, detail = _search_memories.ensure_index_current(self.tmp, "mdctx")
        self.assertTrue(ok)
        self.assertEqual(detail, "no-engine-script")
        run_mock.assert_not_called()

    def test_invokes_canonical_script_ensure_in_project_root(self):
        script = self.tmp / "reindex-passive-memories.sh"
        script.write_text("#!/usr/bin/env bash\n")
        proc = _fake_proc(returncode=0, stdout='{"status":"rebuilt"}')
        with patch.object(_search_memories, "index_engine_script", return_value=script):
            with patch("subprocess.Popen", return_value=proc) as popen_mock:
                ok, _ = _search_memories.ensure_index_current(self.tmp, "qmd")
        self.assertTrue(ok)
        args, kwargs = popen_mock.call_args
        self.assertEqual(args[0], ["bash", str(script), "--ensure"])
        self.assertEqual(kwargs["cwd"], str(self.tmp))
        # The resolved provider is handed to the script so both agree.
        self.assertEqual(kwargs["env"]["DEVBOT_MEMORY_SEARCH_PROVIDER"], "qmd")
        # Own session, so a timeout can reap the engine grandchild too.
        self.assertTrue(kwargs["start_new_session"])

    def test_nonzero_exit_warns_and_is_fail_open(self):
        script = self.tmp / "reindex-passive-memories.sh"
        script.write_text("#!/usr/bin/env bash\n")
        proc = _fake_proc(returncode=1, stderr="boom")
        with patch.object(_search_memories, "index_engine_script", return_value=script):
            with patch("subprocess.Popen", return_value=proc):
                with patch("sys.stderr", new_callable=io.StringIO) as err:
                    ok, detail = _search_memories.ensure_index_current(self.tmp, "mdctx")
        self.assertFalse(ok)
        self.assertIn("boom", detail)
        self.assertIn("WARN", err.getvalue())

    def test_timeout_kills_the_process_group_and_is_fail_open(self):
        script = self.tmp / "reindex-passive-memories.sh"
        script.write_text("#!/usr/bin/env bash\n")
        proc = _fake_proc(timeout=True)
        with patch.object(_search_memories, "index_engine_script", return_value=script):
            with patch("subprocess.Popen", return_value=proc):
                with patch.object(_search_memories.os, "killpg") as killpg:
                    with patch("sys.stderr", new_callable=io.StringIO) as err:
                        ok, detail = _search_memories.ensure_index_current(self.tmp, "mdctx")
        self.assertFalse(ok)
        self.assertIn("timed out", detail)
        self.assertIn("WARN", err.getvalue())
        killpg.assert_called_once()

    def test_current_status_is_confirmed_current(self):
        script = self.tmp / "reindex-passive-memories.sh"
        script.write_text("#!/usr/bin/env bash\n")
        proc = _fake_proc(returncode=0, stdout='{"status":"current"}')
        with patch.object(_search_memories, "index_engine_script", return_value=script):
            with patch("subprocess.Popen", return_value=proc):
                ok, _ = _search_memories.ensure_index_current(self.tmp, "mdctx")
        self.assertTrue(ok)

    def test_stale_status_warns_on_stderr_and_is_not_ok(self):
        # The script is fail-open (exit 0) on a failed refresh and reports it in
        # the JSON status — the caller must not read that as success.
        script = self.tmp / "reindex-passive-memories.sh"
        script.write_text("#!/usr/bin/env bash\n")
        proc = _fake_proc(returncode=0, stdout='{"status":"stale","reason":"rebuild-failed"}')
        with patch.object(_search_memories, "index_engine_script", return_value=script):
            with patch("subprocess.Popen", return_value=proc):
                with patch("sys.stderr", new_callable=io.StringIO) as err:
                    ok, detail = _search_memories.ensure_index_current(self.tmp, "mdctx")
        self.assertFalse(ok)
        self.assertEqual(detail, "rebuild-failed")
        self.assertIn("WARN", err.getvalue())

    def test_default_timeout_exceeds_the_engine_lock_wait(self):
        # F1: the outer cap must exceed the engine's own lock wait plus a build
        # budget, or python kills a legitimate rebuild mid-flight.
        if "SEARCH_MEMORIES_ENSURE_TIMEOUT" in os.environ:
            self.skipTest("SEARCH_MEMORIES_ENSURE_TIMEOUT overrides the default")
        engine = _MODULE_PATH.parent.parent / "reindex-passive-memories.sh"
        found = re.search(r"REINDEX_ENSURE_WAIT:-(\d+)", engine.read_text())
        engine_wait = int(found.group(1)) if found else 0
        self.assertGreater(engine_wait, 0, "engine lock-wait default not found in the script")
        self.assertGreater(_search_memories.INDEX_ENSURE_TIMEOUT, engine_wait)


class TestMainEngineDispatch(unittest.TestCase):
    """main() routes to search_md_search under provider md-search,
    search_mdctx under mdctx and search_qmd under qmd — the three engines are
    interchangeable behind one CLI."""

    def _run_main(self, provider, search_ret, body_ret, monkey):
        """Run main with patched provider + engine fns; returns captured fmt out."""
        args = ["--query", "q1"]
        captured = {}

        def fake_search_qmd(*a, **k):
            captured["qmd"] = True
            return search_ret

        def fake_search_mdctx(*a, **k):
            captured["mdctx"] = True
            return search_ret

        def fake_search_md_search(*a, **k):
            captured["md-search"] = True
            return search_ret

        def fake_fetch(path):
            captured.setdefault("fetches", []).append(path)
            return body_ret

        with patch.object(_search_memories, "resolve_provider", return_value=provider), \
             patch.object(_search_memories, "ensure_index_current", return_value=(True, "")), \
             patch.object(_search_memories, "search_qmd", side_effect=fake_search_qmd), \
             patch.object(_search_memories, "search_mdctx", side_effect=fake_search_mdctx), \
             patch.object(_search_memories, "search_md_search", side_effect=fake_search_md_search), \
             patch.object(_search_memories, "fetch_file_body", side_effect=fake_fetch), \
             patch.object(_search_memories, "fetch_mdctx_body", side_effect=fake_fetch), \
             patch.object(sys, "argv", ["search-memories"] + args):
            _search_memories.main()
        return captured

    def test_provider_md_search_routes_to_search_md_search(self):
        f = Path(tempfile.mkdtemp()) / "a.md"
        f.write_text("# A\n\nbody")
        captured = self._run_main("md-search", ([{"file": str(f), "score": 1.0, "title": "A"}], None), ("body", None), None)
        self.assertIn("md-search", captured)
        self.assertNotIn("mdctx", captured)
        self.assertNotIn("qmd", captured)

    def test_provider_mdctx_routes_to_search_mdctx(self):
        f = Path(tempfile.mkdtemp()) / "a.md"
        f.write_text("# A\n\nbody")
        captured = self._run_main("mdctx", ([{"file": str(f), "score": 1.0, "title": "A"}], None), ("body", None), None)
        self.assertIn("mdctx", captured)
        self.assertNotIn("qmd", captured)
        self.assertNotIn("md-search", captured)

    def test_provider_qmd_routes_to_search_qmd(self):
        captured = self._run_main("qmd", ([{"file": "qmd://x.md", "score": 1.0}], None), ("body", None), None)
        self.assertIn("qmd", captured)
        self.assertNotIn("mdctx", captured)
        self.assertNotIn("md-search", captured)


# ---------------------------------------------------------------------------
# polyrepo scope resolution
# ---------------------------------------------------------------------------

_REAL_SHARED = _MODULE_PATH.parents[4] / "_shared"


class _SandboxTest(unittest.TestCase):
    """Base: a temp devbot root with the shared helpers symlinked in."""

    def setUp(self):
        self.tmpdir = tempfile.TemporaryDirectory()
        self.root = Path(self.tmpdir.name)
        self.devbot = self.root / "devbot"
        shared = self.devbot / "src" / "_shared"
        shared.mkdir(parents=True)
        for name in ("read_jsonc.py", "resolve_project.py"):
            os.symlink(_REAL_SHARED / name, shared / name)

    def tearDown(self):
        self.tmpdir.cleanup()

    def _project(self, name):
        path = self.root / name
        path.mkdir(parents=True, exist_ok=True)
        return path

    def _write_projects(self, projects):
        (self.devbot / ".devbot.global.jsonc").write_text(
            json.dumps({"projects": [str(p) for p in projects]})
        )

    def _project_index(self, project, provider="mdctx"):
        """Write and return the project's storage index path."""
        ext = "db" if provider == "md-search" else "json"
        directory = self.devbot / "storage" / f".{provider}" / "projects"
        directory.mkdir(parents=True, exist_ok=True)
        path = directory / f"{Path(project).name}.{ext}"
        path.write_text('{"entries":{"latent/n.md":{}}}')
        return path


class TestResolvePolyrepo(_SandboxTest):
    def test_true_when_project_flag_true(self):
        project = self._project("p")
        (project / ".devbot.project.jsonc").write_text('{"workspace": {"type": "polyrepo"}}')
        self.assertTrue(_search_memories.resolve_polyrepo(project))

    def test_project_false_wins_over_global_true(self):
        project = self._project("p")
        (project / ".devbot.project.jsonc").write_text('{"workspace": {"type": "repo"}}')
        (self.devbot / ".devbot.global.jsonc").write_text('{"workspace": {"type": "polyrepo"}}')
        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            self.assertFalse(_search_memories.resolve_polyrepo(project))

    def test_global_fallback_true(self):
        project = self._project("p")
        (project / ".devbot.project.jsonc").write_text('{"project_name": "p"}')
        (self.devbot / ".devbot.global.jsonc").write_text('{"workspace": {"type": "polyrepo"}}')
        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            self.assertTrue(_search_memories.resolve_polyrepo(project))

    def test_default_false(self):
        project = self._project("p")
        (self.devbot / ".devbot.global.jsonc").write_text("{}")
        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            self.assertFalse(_search_memories.resolve_polyrepo(project))


class TestPolyrepoReadProjects(_SandboxTest):
    def test_focus_projects_then_polyrepo(self):
        a = self._project("a")
        b = self._project("b")
        sup = self._project("sup")
        self._write_projects([a, b])
        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            roots = _search_memories.polyrepo_read_projects(
                sup, [str(a / "x.py"), str(b / "y.py"), str(a / "z.py")]
            )
        self.assertEqual([str(r) for r in roots], [str(a), str(b), str(sup)])

    def test_no_focus_yields_only_polyrepo(self):
        sup = self._project("sup")
        self._write_projects([])
        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            roots = _search_memories.polyrepo_read_projects(sup, [])
        self.assertEqual([str(r) for r in roots], [str(sup)])

    def test_unresolvable_focus_is_ignored(self):
        sup = self._project("sup")
        self._write_projects([])
        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            roots = _search_memories.polyrepo_read_projects(sup, [str(self.root / "nope")])
        self.assertEqual([str(r) for r in roots], [str(sup)])

    def test_polyrepo_appears_once_when_a_focus_resolves_to_it(self):
        sup = self._project("sup")
        self._write_projects([sup])
        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            roots = _search_memories.polyrepo_read_projects(sup, [str(sup / "f.md")])
        self.assertEqual([str(r) for r in roots], [str(sup)])


class TestScopedMdctxPairs(_SandboxTest):
    def _scaffold(self, project):
        self._project_index(project, "mdctx")
        (project / ".agents" / "memory").mkdir(parents=True, exist_ok=True)
        return project

    def test_project_pairs_then_global(self):
        a = self._scaffold(self._project("a"))
        sup = self._scaffold(self._project("sup"))
        (self.devbot / "storage" / ".mdctx").mkdir(parents=True, exist_ok=True)
        (self.devbot / "storage" / ".mdctx" / "context-index.json").write_text("{}")
        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            pairs = _search_memories._scoped_mdctx_pairs([a, sup])
        self.assertEqual(len(pairs), 3)
        self.assertEqual([p[2] for p in pairs], ["project", "project", "global"])
        # group = read-set position; the global pair is group -1
        self.assertEqual([p[3] for p in pairs], [0, 1, -1])
        self.assertEqual(str(pairs[0][0]), str(a / ".agents" / "memory"))

    def test_default_latent_collection_honours_a_legacy_whole_memory_record(self):
        a = self._scaffold(self._project("a"))
        (a / ".agents" / "memory" / "latent").mkdir(parents=True, exist_ok=True)
        index = self._project_index(a, "mdctx")
        index.with_suffix(".record.json").write_text(
            '{"branch":"main","provider":"mdctx","corpus":"memory"}'
        )
        collections = [
            {
                "key": "project",
                "path": str(a / ".agents" / "memory" / "latent"),
                "semantic": False,
                "physical": "a",
                "kind": "project",
                "source": "default",
                "exists": True,
                "index": str(index),
            },
        ]

        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            pairs = _search_memories._scoped_mdctx_pairs([a], collections)

        self.assertEqual(str(pairs[0][0]), str(a / ".agents" / "memory"))

    def test_skips_projects_without_an_index(self):
        a = self._project("a")  # no .mdctx/index
        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            pairs = _search_memories._scoped_mdctx_pairs([a])
        self.assertEqual(pairs, [])

    def test_selected_project_entry_limits_the_project_pairs(self):
        a = self._scaffold(self._project("a"))
        b = self._scaffold(self._project("b"))
        (self.devbot / "storage" / ".mdctx").mkdir(parents=True, exist_ok=True)
        (self.devbot / "storage" / ".mdctx" / "context-index.json").write_text("{}")
        collections = [
            {"key": "project", "path": str(b / ".agents" / "memory"),
             "semantic": False, "physical": "b", "kind": "project",
             "source": "project", "exists": True,
             "index": str(self._project_index(b, "mdctx"))},
        ]

        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            pairs = _search_memories._scoped_mdctx_pairs([a, b], collections)

        self.assertEqual([p[3] for p in pairs if p[2] == "project"], [1])

    def test_configured_project_root_wins_over_the_conventional_memory_dir(self):
        project = self._project("docs-project")
        docs = project / "docs"
        docs.mkdir()
        index = self._project_index(project, "mdctx")
        (project / ".devbot.project.jsonc").write_text(
            '{"project_name":"docs-project"}'
        )
        collections = [
            {"key": "project", "path": str(docs), "semantic": False,
             "physical": "docs-project", "kind": "project",
             "source": "project", "exists": True,
             "index": str(index)},
            {"key": "global", "path": str(self.devbot / "storage" / "global-memories"),
             "semantic": False, "physical": "dev-bot-global", "kind": "global",
             "source": "default", "exists": True,
             "index": str(self.devbot / "storage" / ".mdctx" / "context-index.json")},
        ]
        (self.devbot / "storage" / ".mdctx").mkdir(parents=True, exist_ok=True)
        (self.devbot / "storage" / ".mdctx" / "context-index.json").write_text("{}")

        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            pairs = _search_memories._scoped_mdctx_pairs([project], collections)

        project_pair = next(p for p in pairs if p[2] == "project")
        self.assertEqual(project_pair[0], docs.resolve())


class TestScopedMdSearchPairs(_SandboxTest):
    """The md-search read set maps each project root to its storage index."""

    def _scaffold(self, project):
        (project / ".agents" / "memory" / "latent").mkdir(parents=True, exist_ok=True)
        self._project_index(project, "md-search")
        return project

    def test_project_pairs_then_global(self):
        a = self._scaffold(self._project("a"))
        sup = self._scaffold(self._project("sup"))
        (self.devbot / "storage" / ".md-search").mkdir(parents=True, exist_ok=True)
        (self.devbot / "storage" / ".md-search" / "index.db").write_bytes(b"db")
        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            pairs = _search_memories._scoped_md_search_pairs([a, sup])
        self.assertEqual([p[2] for p in pairs], ["project", "project", "global"])
        self.assertEqual([p[3] for p in pairs], [0, 1, -1])
        self.assertEqual(
            str(pairs[0][0]), str(a / ".agents" / "memory" / "latent")
        )
        self.assertEqual(
            pairs[0][1],
            self.devbot / "storage" / ".md-search" / "projects" / "a.db",
        )

    def test_two_projects_get_distinct_storage_indexes(self):
        a = self._scaffold(self._project("a"))
        b = self._scaffold(self._project("b"))
        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            pairs = _search_memories._scoped_md_search_pairs([a, b])
        self.assertEqual(len(pairs), 2)
        self.assertNotEqual(pairs[0][1], pairs[1][1])


class TestProjectIndexPathFallback(_SandboxTest):
    def test_duplicate_basenames_get_distinct_fallback_paths(self):
        one = self.root / "one" / "app"
        two = self.root / "two" / "app"
        one.mkdir(parents=True)
        two.mkdir(parents=True)
        self._write_projects([one, two])
        with patch.object(_search_memories, "_import_memory_collections", return_value=None), \
             patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            first = _search_memories.project_index_path(one, "md-search")
            second = _search_memories.project_index_path(two, "md-search")
        self.assertNotEqual(first, second)
        self.assertTrue(first.name.startswith("app-"), first.name)
        self.assertTrue(second.name.startswith("app-"), second.name)


class TestSearchQmdScoped(unittest.TestCase):
    @staticmethod
    def _out(files):
        return json.dumps({"results": [{"file": f, "score": s} for f, s in files]})

    def test_merges_collections_and_dedupes_global(self):
        with patch.object(_search_memories, "run_qmd_cli") as mock_run:
            mock_run.side_effect = [
                (self._out([("a.md", 0.5), ("g.md", 0.1)]), None),
                (self._out([("b.md", 0.9), ("g.md", 0.1)]), None),
            ]
            results, err = _search_memories.search_qmd_scoped(["q"], ["a", "b"], 10)
        self.assertIsNone(err)
        self.assertEqual([r["file"] for r in results], ["b.md", "a.md", "g.md"])

    def test_skips_a_missing_collection(self):
        with patch.object(_search_memories, "run_qmd_cli") as mock_run:
            mock_run.side_effect = [
                (None, "Collection not found: gone"),
                (self._out([("b.md", 0.9)]), None),
            ]
            results, err = _search_memories.search_qmd_scoped(["q"], ["gone", "b"], 10)
        self.assertIsNone(err)
        self.assertEqual([r["file"] for r in results], ["b.md"])

    def test_propagates_a_real_error(self):
        with patch.object(_search_memories, "run_qmd_cli", return_value=(None, "qmd crashed")):
            results, err = _search_memories.search_qmd_scoped(["q"], ["a"], 10)
        self.assertIsNone(results)
        self.assertIn("qmd crashed", err)

    def test_no_collections_still_searches_the_global_store(self):
        with patch.object(_search_memories, "run_qmd_cli", return_value=("[]", None)):
            results, err = _search_memories.search_qmd_scoped(["q"], [], 10)
        self.assertEqual(results, [])
        self.assertIsNone(err)

    def test_all_collections_missing_falls_back_to_global(self):
        with patch.object(_search_memories, "run_qmd_cli") as mock_run:
            mock_run.side_effect = [
                (None, "Collection not found: gone1"),
                (None, "Collection not found: gone2"),
                (self._out([("g.md", 0.5)]), None),
            ]
            results, err = _search_memories.search_qmd_scoped(["q"], ["gone1", "gone2"], 10)
        self.assertIsNone(err)
        self.assertEqual([r["file"] for r in results], ["g.md"])


class TestSearchMdctxScoped(_SandboxTest):
    def _scaffold(self, project, content):
        latent = project / ".agents" / "memory" / "latent"
        latent.mkdir(parents=True, exist_ok=True)
        (latent / "n.md").write_text(content)
        self._project_index(project, "mdctx")
        return project

    def test_legacy_index_without_a_record_is_rooted_at_latent(self):
        project = self._project("legacy-root")
        (project / ".mdctx").mkdir(parents=True, exist_ok=True)
        index = project / ".mdctx" / "context-index.json"
        index.write_text('{"entries":{"a.md":{}}}')
        self.assertEqual(
            _search_memories._index_corpus_root(project, index),
            project / ".agents" / "memory" / "latent",
        )

    def test_explicit_index_root_wins_over_entry_prefixes(self):
        project = self._project("explicit-root")
        (project / ".mdctx").mkdir(parents=True, exist_ok=True)
        index = project / ".mdctx" / "context-index.json"
        root = project / ".agents" / "memory" / "latent"
        index.write_text(
            '{"root":"' + str(root) + '","entries":{"work/note.md":{}}}'
        )
        self.assertEqual(
            _search_memories._index_corpus_root(project, index),
            project / ".agents" / "memory" / "latent",
        )

    def test_relative_index_root_is_resolved_against_the_index_directory(self):
        project = self._project("relative-root")
        (project / ".mdctx").mkdir(parents=True, exist_ok=True)
        index = project / ".mdctx" / "context-index.json"
        index.write_text(
            '{"root":"../.agents/memory/latent","entries":{"work/note.md":{}}}'
        )
        self.assertEqual(
            _search_memories._index_corpus_root(project, index),
            project / ".agents" / "memory" / "latent",
        )

    def test_nested_index_entries_are_rooted_at_the_memory_tree(self):
        project = self._project("memory-root")
        (project / ".mdctx").mkdir(parents=True, exist_ok=True)
        index = project / ".mdctx" / "context-index.json"
        index.write_text('{"entries":{"latent/a.md":{}}}')
        self.assertEqual(
            _search_memories._index_corpus_root(project, index),
            project / ".agents" / "memory",
        )

    def test_merges_project_and_polyrepo_hits_before_global(self):
        a = self._scaffold(self._project("a"), "# A\n\nfile aaa")
        sup = self._scaffold(self._project("sup"), "# S\n\nfile sss")
        (self.devbot / "storage" / ".mdctx").mkdir(parents=True, exist_ok=True)
        (self.devbot / "storage" / "global-memories").mkdir(parents=True)
        (self.devbot / "storage" / "global-memories" / "g.md").write_text("# G\n\nfile ggg")
        (self.devbot / "storage" / ".mdctx" / "context-index.json").write_text("{}")

        def hit(rel, score):
            return json.dumps([{"path": rel, "score": score, "title": ""}])

        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            with patch.object(
                _search_memories,
                "run_mdctx_cli",
                side_effect=[(hit("latent/n.md", 0.4), None), (hit("latent/n.md", 0.9), None), (hit("g.md", 9.9), None)],
            ):
                results, err = _search_memories.search_mdctx(
                    ["q"], sup, 10, projects=[a, sup]
                )
        self.assertIsNone(err)
        files = [r["file"] for r in results]
        # Both project hits precede the (far higher scoring) global hit; the
        # two project hits are ordered by their own scores (sup 0.9 > a 0.4).
        self.assertEqual(
            set(files[:2]),
            {
                str((a / ".agents" / "memory" / "latent" / "n.md").resolve()),
                str((sup / ".agents" / "memory" / "latent" / "n.md").resolve()),
            },
        )
        self.assertTrue(files[2].startswith(str(self.devbot / "storage")))

    def test_reserves_a_slot_for_the_global_store_at_a_tight_window(self):
        # A full project window must not bury the shipped knowledge base: one
        # slot goes to the non-project stores (audit-03 N4).
        a = self._scaffold(self._project("tight-a"), "# A\n\nfile aaa")
        b = self._scaffold(self._project("tight-b"), "# B\n\nfile bbb")
        (self.devbot / "storage" / ".mdctx").mkdir(parents=True, exist_ok=True)
        (self.devbot / "storage" / "global-memories").mkdir(parents=True)
        (self.devbot / "storage" / "global-memories" / "g.md").write_text("# G\n\nfile ggg")
        (self.devbot / "storage" / ".mdctx" / "context-index.json").write_text("{}")

        def hit(rel, score):
            return json.dumps([{"path": rel, "score": score, "title": ""}])

        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            with patch.object(
                _search_memories,
                "run_mdctx_cli",
                side_effect=[
                    (hit("latent/n.md", 9.0), None),
                    (hit("latent/n.md", 8.0), None),
                    (hit("g.md", 0.1), None),
                ],
            ):
                results, err = _search_memories.search_mdctx(
                    ["q"], a, 2, projects=[a, b]
                )
        self.assertIsNone(err)
        files = [r["file"] for r in results]
        self.assertEqual(len(files), 2)
        self.assertTrue(files[0].startswith(str(a / ".agents")), files)
        self.assertTrue(files[1].startswith(str(self.devbot / "storage")), files)

    def test_the_project_vault_keeps_a_single_slot_window(self):
        project = self._scaffold(self._project("single"), "# A\n\nfile aaa")
        (self.devbot / "storage" / ".mdctx").mkdir(parents=True, exist_ok=True)
        (self.devbot / "storage" / "global-memories").mkdir(parents=True)
        (self.devbot / "storage" / "global-memories" / "g.md").write_text("# G")
        (self.devbot / "storage" / ".mdctx" / "context-index.json").write_text("{}")

        def hit(rel, score):
            return json.dumps([{"path": rel, "score": score, "title": ""}])

        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            with patch.object(
                _search_memories,
                "run_mdctx_cli",
                side_effect=[(hit("latent/n.md", 1.0), None), (hit("g.md", 9.0), None)],
            ):
                results, err = _search_memories.search_mdctx(["q"], project, 1)
        self.assertIsNone(err)
        self.assertEqual(
            results[0]["file"],
            str((project / ".agents" / "memory" / "latent" / "n.md").resolve()),
        )


class TestConfiguredCollections(_SandboxTest):
    def _project(self, name):
        path = super()._project(name)
        (path / ".agents" / "memory" / "latent").mkdir(parents=True, exist_ok=True)
        return path

    def _run_main(self, project, extra_args=None):
        seen = {}

        def fake_scoped(queries, collections, max_results, include_global=True):
            seen["collections"] = collections
            seen["include_global"] = include_global
            return [], None

        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot), \
             patch.object(_search_memories, "resolve_provider", return_value="qmd"), \
             patch.object(_search_memories, "resolve_session_polyrepo", return_value=None), \
             patch.object(_search_memories, "ensure_index_current", return_value=(True, "")), \
             patch.object(_search_memories, "search_qmd_scoped", side_effect=fake_scoped), \
             patch.object(_search_memories.os, "getcwd", return_value=str(project)), \
             patch.object(sys, "argv", ["search-memories", "--query", "q"] + (extra_args or [])):
            _search_memories.main()
        return seen

    def test_session_collections_merges_project_global_and_customs(self):
        project = self._project("proj")
        (project / ".devbot.project.jsonc").write_text(
            json.dumps(
                {
                    "project_name": "proj-name",
                    "memory_collections": {"notes": {"path": "~/notes", "semantic": True}},
                }
            )
        )

        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            entries = _search_memories.session_collections(project, [project])

        self.assertEqual([e["key"] for e in entries], ["project", "global", "notes"])
        notes = next(e for e in entries if e["key"] == "notes")
        self.assertTrue(notes["physical"].startswith("dev-bot-custom-"))
        self.assertTrue(notes["semantic"])

    def test_polyrepo_takes_project_slots_from_the_read_set(self):
        a = self._project("a")
        sup = self._project("sup")
        (a / ".devbot.project.jsonc").write_text('{"project_name": "a-name"}')
        (sup / ".devbot.project.jsonc").write_text(
            '{"project_name": "sup-name", '
            '"memory_collections": {"notes": {"path": "/notes"}}}'
        )

        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            entries = _search_memories.session_collections(sup, [a, sup])

        physicals = [e["physical"] for e in entries]
        self.assertEqual(physicals[:3], ["a-name", "sup-name", "dev-bot-global"])
        self.assertTrue(physicals[3].startswith("dev-bot-custom-"))

    def test_main_qmd_searches_custom_collections(self):
        project = self._project("proj")
        docs = project / "docs"
        docs.mkdir()
        (self.devbot / "storage" / "global-memories").mkdir(
            parents=True, exist_ok=True
        )
        (project / ".devbot.project.jsonc").write_text(
            json.dumps(
                {
                    "project_name": "proj-name",
                    "memory_collections": {"notes": {"path": str(docs)}},
                }
            )
        )

        seen = self._run_main(project)

        self.assertEqual(seen["collections"][0], "proj-name")
        self.assertTrue(seen["collections"][1].startswith("dev-bot-custom-"))
        self.assertTrue(seen["include_global"])

    def test_main_qmd_skips_a_missing_collection_root(self):
        project = self._project("proj")
        (project / ".devbot.project.jsonc").write_text(
            json.dumps(
                {
                    "project_name": "proj-name",
                    "memory_collections": {"gone": {"path": "/does/not/exist"}},
                }
            )
        )

        seen = self._run_main(project)

        self.assertEqual(seen["collections"], ["proj-name"])
        self.assertFalse(seen["include_global"])

    def test_main_qmd_collection_override_selects_one_key(self):
        project = self._project("proj")
        docs = project / "docs"
        docs.mkdir()
        (project / ".devbot.project.jsonc").write_text(
            json.dumps(
                {
                    "project_name": "proj-name",
                    "memory_collections": {"notes": {"path": str(docs)}},
                }
            )
        )

        seen = self._run_main(project, ["--collection", "notes"])

        self.assertEqual(len(seen["collections"]), 1)
        self.assertTrue(
            seen["collections"][0].startswith("dev-bot-custom-")
        )
        self.assertFalse(seen["include_global"])

    def test_main_qmd_collection_key_wins_over_a_matching_physical_name(self):
        project = self._project("proj")
        docs = project / "docs"
        docs.mkdir()
        (project / ".devbot.project.jsonc").write_text(
            json.dumps(
                {
                    "project_name": "notes",
                    "memory_collections": {"notes": {"path": str(docs)}},
                }
            )
        )

        seen = self._run_main(project, ["--collection", "notes"])

        self.assertEqual(len(seen["collections"]), 1)
        self.assertTrue(
            seen["collections"][0].startswith("dev-bot-custom-")
        )

    def test_main_qmd_collection_override_accepts_an_ad_hoc_collection(self):
        project = self._project("proj")
        (project / ".devbot.project.jsonc").write_text('{"project_name": "proj-name"}')

        seen = self._run_main(project, ["--collection", "ad-hoc"])

        self.assertEqual(seen["collections"], ["ad-hoc"])
        self.assertFalse(seen["include_global"])

    def test_main_qmd_notices_the_reserved_semantic_flag(self):
        project = self._project("proj")
        (project / ".devbot.project.jsonc").write_text(
            json.dumps(
                {
                    "project_name": "proj-name",
                    "memory_collections": {
                        "notes": {"path": "/notes", "semantic": True}
                    },
                }
            )
        )
        err = io.StringIO()

        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot), \
             patch.object(_search_memories, "resolve_provider", return_value="qmd"), \
             patch.object(_search_memories, "resolve_session_polyrepo", return_value=None), \
             patch.object(_search_memories, "ensure_index_current", return_value=(True, "")), \
             patch.object(_search_memories, "search_qmd_scoped", return_value=([], None)), \
             patch.object(_search_memories.os, "getcwd", return_value=str(project)), \
             patch.object(sys, "argv", ["search-memories", "--query", "q"]), \
             redirect_stderr(err):
            _search_memories.main()

        self.assertIn("semantic is reserved", err.getvalue())

    def test_mdctx_pairs_include_custom_collection_indexes(self):
        project = self._project("proj")
        project_index = self._project_index(project, "mdctx")
        collections = [
            {"key": "project", "path": str(project / ".agents" / "memory"),
             "semantic": False, "physical": "proj", "kind": "project",
             "source": "project", "exists": True,
             "index": str(project_index)},
            {"key": "global", "path": str(self.devbot / "storage" / "global-memories"),
             "semantic": False, "physical": "dev-bot-global", "kind": "global",
             "source": "default", "exists": True,
             "index": str(self.devbot / "storage" / ".mdctx" / "context-index.json")},
            {"key": "notes", "path": "/notes", "semantic": False,
             "physical": "dev-bot-custom-notes", "kind": "custom",
             "source": "project", "exists": True,
             "index": str(self.devbot / "storage" / ".mdctx" / "collections" / "notes.json")},
        ]
        (self.devbot / "storage" / ".mdctx" / "collections").mkdir(parents=True)
        (self.devbot / "storage" / ".mdctx" / "context-index.json").write_text("{}")
        (self.devbot / "storage" / ".mdctx" / "collections" / "notes.json").write_text("{}")

        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot):
            pairs = _search_memories._scoped_mdctx_pairs([project], collections)

        self.assertEqual([p[2] for p in pairs], ["project", "global", "custom"])
        self.assertEqual(pairs[2][0], Path("/notes"))
        self.assertEqual(pairs[2][4], "notes")


class TestMainPolyrepoScope(_SandboxTest):
    def test_main_ensures_and_searches_the_read_set(self):
        ensured = []
        seen = {}

        def fake_ensure(root, provider):
            ensured.append(str(root))
            return True, ""

        def fake_search(queries, project_root, max_results, projects=None, collections=None, fallback_latent_root=False):
            seen["projects"] = [str(p) for p in (projects or [])]
            return [], None

        sup = Path("/sup")
        a = Path("/a")
        with patch.object(_search_memories, "resolve_provider", return_value="mdctx"), \
             patch.object(_search_memories, "resolve_session_polyrepo", return_value=sup), \
             patch.object(_search_memories, "polyrepo_read_projects", return_value=[a, sup]), \
             patch.object(_search_memories, "ensure_index_current", side_effect=fake_ensure), \
             patch.object(_search_memories, "search_mdctx", side_effect=fake_search), \
             patch.object(sys, "argv", ["search-memories", "--query", "q", "--focus", "/a/x"]):
            _search_memories.main()
        self.assertEqual(ensured, ["/a", "/sup"])
        self.assertEqual(seen["projects"], ["/a", "/sup"])

    def test_main_project_flag_in_a_polyrepo_session_keeps_polyrepo_scoping(self):
        sup = self._project("sup")
        child = self._project("child")
        (sup / ".devbot.project.jsonc").write_text('{"workspace": {"type": "polyrepo"}}')
        (child / ".devbot.project.jsonc").write_text('{"project_name": "child"}')
        self._write_projects([sup, child])
        ensured, seen = [], {}

        def fake_ensure(root, provider):
            ensured.append(str(root))
            return True, ""

        def fake_search(queries, project_root, max_results, projects=None, collections=None, fallback_latent_root=False):
            seen["projects"] = [str(p) for p in (projects or [])]
            return [], None

        with patch.object(_search_memories, "DEVBOT_ROOT", self.devbot), \
             patch.object(_search_memories, "resolve_provider", return_value="mdctx"), \
             patch.object(_search_memories, "ensure_index_current", side_effect=fake_ensure), \
             patch.object(_search_memories, "search_mdctx", side_effect=fake_search), \
             patch.object(_search_memories.os, "getcwd", return_value=str(sup)), \
             patch.object(sys, "argv", ["search-memories", "--query", "q", "--project", str(child)]):
            _search_memories.main()
        self.assertEqual(seen["projects"], [str(child), str(sup)])
        self.assertEqual(ensured, [str(child), str(sup)])

    def test_main_qmd_polyrepo_uses_scoped_collections(self):
        seen = {}

        def fake_scoped(queries, collections, max_results, include_global=True):
            seen["collections"] = collections
            return [], None

        a = self._project("a")
        sup = self._project("sup")
        (a / ".agents" / "memory" / "latent").mkdir(parents=True)
        (sup / ".agents" / "memory" / "latent").mkdir(parents=True)
        (a / ".devbot.project.jsonc").write_text('{"project_name": "a-name"}')
        (sup / ".devbot.project.jsonc").write_text('{"project_name": "sup-name"}')
        with patch.object(_search_memories, "resolve_provider", return_value="qmd"), \
             patch.object(_search_memories, "resolve_session_polyrepo", return_value=sup), \
             patch.object(_search_memories, "polyrepo_read_projects", return_value=[a, sup]), \
             patch.object(_search_memories, "ensure_index_current", return_value=(True, "")), \
             patch.object(_search_memories, "search_qmd_scoped", side_effect=fake_scoped), \
             patch.object(sys, "argv", ["search-memories", "--query", "q"]):
            _search_memories.main()
        self.assertEqual(seen["collections"], ["a-name", "sup-name"])

    def test_main_qmd_warns_on_collection_name_collision(self):
        seen = {}

        def fake_scoped(queries, collections, max_results, include_global=True):
            seen["collections"] = collections
            return [], None

        a = self._project("a")
        b = self._project("b")
        (a / ".agents" / "memory" / "latent").mkdir(parents=True)
        (b / ".agents" / "memory" / "latent").mkdir(parents=True)
        (a / ".devbot.project.jsonc").write_text('{"project_name": "same"}')
        (b / ".devbot.project.jsonc").write_text('{"project_name": "same"}')
        err = io.StringIO()
        with patch.object(_search_memories, "resolve_provider", return_value="qmd"), \
             patch.object(_search_memories, "resolve_session_polyrepo", return_value=a), \
             patch.object(_search_memories, "polyrepo_read_projects", return_value=[a, b]), \
             patch.object(_search_memories, "ensure_index_current", return_value=(True, "")), \
             patch.object(_search_memories, "search_qmd_scoped", side_effect=fake_scoped), \
             patch.object(sys, "argv", ["search-memories", "--query", "q"]), \
             redirect_stderr(err):
            _search_memories.main()
        self.assertEqual(seen["collections"], ["same"])
        self.assertIn("WARN", err.getvalue())


class TestNonPolyrepoUnchanged(unittest.TestCase):
    """D9: a non-polyrepo session is inert — `--focus` changes nothing."""

    def test_main_ignores_focus_and_scopes_to_the_project(self):
        ensured = []
        seen = {}
        cwd = str(Path(os.getcwd()))

        def fake_ensure(root, provider):
            ensured.append(str(root))
            return True, ""

        def fake_search(queries, project_root, max_results, projects=None, collections=None, fallback_latent_root=False):
            seen["projects"] = [str(p) for p in (projects or [])]
            return [], None

        with patch.object(_search_memories, "resolve_provider", return_value="mdctx"), \
             patch.object(_search_memories, "resolve_session_polyrepo", return_value=None), \
             patch.object(_search_memories, "ensure_index_current", side_effect=fake_ensure), \
             patch.object(_search_memories, "search_mdctx", side_effect=fake_search), \
             patch.object(sys, "argv", ["search-memories", "--query", "q", "--focus", "/somewhere/x.md"]):
            _search_memories.main()
        self.assertEqual(ensured, [cwd])
        self.assertEqual(seen["projects"], [cwd])


class HyphenWideningTest(unittest.TestCase):
    """A pasted slug finds nothing; the salted words do (audit-03 N4)."""

    def test_main_retries_a_slug_query_with_its_words(self):
        # The call site, not just the helper: reverting the dispatch to a plain
        # search_mdctx(args.query, ...) leaves the helper tests green.
        calls = []

        def fake_search(queries, project_root, max_results, projects=None,
                        collections=None, fallback_latent_root=False):
            calls.append(list(queries))
            return ([] if len(calls) == 1 else [{"file": "hit"}]), None

        with patch.object(_search_memories, "resolve_provider", return_value="mdctx"), \
             patch.object(_search_memories, "resolve_session_polyrepo", return_value=None), \
             patch.object(_search_memories, "ensure_index_current",
                          side_effect=lambda root, provider: (True, "")), \
             patch.object(_search_memories, "search_mdctx", side_effect=fake_search), \
             patch.object(sys, "argv",
                          ["search-memories", "--query", "kube-linter-grep-target-archive"]):
            _search_memories.main()

        self.assertEqual(len(calls), 2)
        self.assertEqual(calls[0], ["kube-linter-grep-target-archive"])
        self.assertIn("kube linter grep target archive", calls[1])

    def test_a_slug_is_widened_into_its_words(self):
        widened = _search_memories.split_hyphenated_queries(
            ["kube-linter-grep-must-target-archive"]
        )
        self.assertIn("kube linter grep must target archive", widened)
        self.assertIn("kube-linter-grep-must-target-archive", widened)

    def test_a_two_word_compound_and_a_plain_query_are_left_alone(self):
        self.assertEqual(
            _search_memories.split_hyphenated_queries(["kube-linter"]), ["kube-linter"]
        )
        self.assertEqual(
            _search_memories.split_hyphenated_queries(["planning workflow"]),
            ["planning workflow"],
        )

    def test_the_search_is_retried_only_after_an_empty_first_pass(self):
        calls = []

        def search(queries):
            calls.append(list(queries))
            return ([] if len(calls) == 1 else [{"file": "hit"}]), None

        results, err = _search_memories.search_with_hyphen_fallback(
            search, ["a-b-c-d"]
        )
        self.assertIsNone(err)
        self.assertEqual(calls[0], ["a-b-c-d"])
        self.assertIn("a b c d", calls[1])
        self.assertEqual(results, [{"file": "hit"}])

    def test_no_retry_without_hyphens_or_when_the_first_pass_hit(self):
        calls = []

        def search(queries):
            calls.append(list(queries))
            return [], None

        _search_memories.search_with_hyphen_fallback(search, ["planning"])
        self.assertEqual(len(calls), 1)

        calls.clear()

        def hitting(queries):
            calls.append(list(queries))
            return [{"file": "hit"}], None

        _search_memories.search_with_hyphen_fallback(hitting, ["a-b-c-d"])
        self.assertEqual(len(calls), 1)


if __name__ == "__main__":
    unittest.main()