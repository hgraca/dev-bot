"""Tests for the dead-link check that guards the vault notes and every skill.

The files an agent reads to orient itself drift silently: a module is removed, a
reference file is renamed, and the note still points at it. These tests pin both
halves — a real link that resolves is accepted, and one that resolves to nothing
fails the build — while prose that merely shows an example link stays quiet.
"""

from __future__ import annotations

import contextlib
import io
import os
import subprocess
import tempfile
import unittest

import check_doc_links
from check_doc_links import check_file, iter_links, main


class IterLinksTest(unittest.TestCase):
    def test_yields_real_links_with_line_numbers(self) -> None:
        text = "intro\nSee [the guide](docs/guide.md) and [the code](src/main.ts).\n"
        self.assertEqual(
            list(iter_links(text)),
            [(2, "docs/guide.md"), (2, "src/main.ts")],
        )

    def test_skips_fenced_code(self) -> None:
        text = "```markdown\nSee [the guide](references/REFERENCE.md).\n```\n"
        self.assertEqual(list(iter_links(text)), [])

    def test_skips_an_ignored_line(self) -> None:
        text = "- e.g. `[X.tsx:42](path/to/X.tsx#L42)`. <!-- doc-links: ignore -->\n"
        self.assertEqual(list(iter_links(text)), [])

    def test_skips_what_is_not_a_file_reference(self) -> None:
        text = (
            "[site](/modules/agentic/refactor)\n"
            "[anchor](#wait)\n"
            "[web](https://example.com/x.md)\n"
            "[mail](mailto:a@b.c)\n"
            "[download](ftp://example.org/file)\n"
            "[open](vscode://file/tmp/x.ts)\n"
            "[book](urn:isbn:0451450523)\n"
            "[template](src/<area>/file.md)\n"
            "[glob](docs/*.md)\n"
        )
        self.assertEqual(list(iter_links(text)), [])


class CheckFileTest(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = self.tmp.name
        self.addCleanup(self.tmp.cleanup)

    def _write(self, relative: str, text: str) -> str:
        path = os.path.join(self.root, relative)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(text)
        return path

    def test_resolves_relative_to_the_file(self) -> None:
        self._write("skill/references/guide.md", "# guide\n")
        note = self._write("skill/SKILL.md", "See [guide](references/guide.md).\n")
        self.assertEqual(check_file(note, self.root), [])

    def test_resolves_relative_to_the_repository_root(self) -> None:
        self._write("docs/mcp-config.md", "# mcp\n")
        note = self._write("skill/SKILL.md", "See [mcp](docs/mcp-config.md).\n")
        self.assertEqual(check_file(note, self.root), [])

    def test_strips_the_anchor_before_checking(self) -> None:
        self._write("skill/references/guide.md", "# guide\n")
        note = self._write("skill/SKILL.md", "See [guide](references/guide.md#usage).\n")
        self.assertEqual(check_file(note, self.root), [])

    def test_strips_a_line_suffix_before_checking(self) -> None:
        self._write("skill/references/guide.md", "# guide\n")
        note = self._write("skill/SKILL.md", "See [guide](references/guide.md:12).\n")
        self.assertEqual(check_file(note, self.root), [])

    def test_accepts_an_angle_bracketed_target(self) -> None:
        self._write("skill/my guide.md", "# guide\n")
        note = self._write("skill/SKILL.md", "See [guide](<my guide.md>).\n")
        self.assertEqual(check_file(note, self.root), [])

    def test_accepts_a_target_with_balanced_parentheses(self) -> None:
        self._write("skill/references/api_(v2).md", "# api\n")
        note = self._write("skill/SKILL.md", "See [guide](references/api_(v2).md).\n")
        self.assertEqual(check_file(note, self.root), [])

    def test_reports_a_link_that_resolves_to_nothing(self) -> None:
        note = self._write("skill/SKILL.md", "See [mcp](references/mcp-config.md).\n")
        self.assertEqual(check_file(note, self.root), [(1, "references/mcp-config.md")])


class MainTest(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = self.tmp.name
        self.addCleanup(self.tmp.cleanup)
        self._git("init", "-q")

    def _git(self, *args: str) -> None:
        subprocess.run(["git", "-C", self.root, *args], check=True, capture_output=True)

    def _write(self, relative: str, text: str) -> None:
        path = os.path.join(self.root, relative)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(text)
        self._git("add", relative)

    def test_checks_the_vault(self) -> None:
        self._write(".agents/memory/active/project.md", "See [gone](src/removed.sh).\n")
        self.assertEqual(main(["--root", self.root]), 1)

    def test_checks_every_skill(self) -> None:
        self._write(".agents/memory/active/project.md", "See [docs](docs/ok.md).\n")
        self._write("src/agentic/dev/skills/demo/SKILL.md", "See [gone](references/mcp.md).\n")
        self._write("docs/ok.md", "# ok\n")
        self._git("add", "docs/ok.md")

        self.assertEqual(main(["--root", self.root]), 1)

    def test_an_empty_scan_fails_instead_of_passing(self) -> None:
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            self.assertEqual(main(["--root", self.root]), 1)
        self.assertIn("ERROR:", output.getvalue())

    def test_a_clean_tree_passes(self) -> None:
        self._write(".agents/memory/active/project.md", "See [docs](docs/ok.md).\n")
        self._write("src/agentic/dev/skills/demo/SKILL.md", "See [docs](docs/ok.md).\n")
        self._write("docs/ok.md", "# ok\n")
        self._git("add", "docs/ok.md")

        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            self.assertEqual(main(["--root", self.root]), 0)
        self.assertIn("2 files clean", output.getvalue())

    def test_names_the_file_and_line_of_a_break(self) -> None:
        self._write(".agents/memory/active/project.md", "See [gone](src/removed.sh).\n")
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            main(["--root", self.root])
        self.assertIn(".agents/memory/active/project.md:1: unresolved link -> src/removed.sh", output.getvalue())
        self.assertIn("doc-links: ignore", output.getvalue())


if __name__ == "__main__":
    unittest.main()
