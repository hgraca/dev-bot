#!/usr/bin/env python3
"""Every devbot-tools tool is named in an instruction an agent reads.

A name check is a smoke detector: it fails a tool named nowhere, never a weakly
routed one. A tool named nowhere ships green and unused.

Usage: python3 -m unittest test_tool_routing.py -v
"""

import json
import pathlib
import re
import subprocess
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[4]

# The markdown a skill, an agent or a command shows a model.
CORPUS_GLOBS = (
    "src/agentic/**/agents/*.md",
    "src/agentic/**/skills/**/*.md",
    "src/agentic/**/commands/*.md",
    "src/tools/**/agents/*.md",
    "src/tools/**/skills/**/*.md",
    "src/tools/**/commands/*.md",
)

# Server launchers, not tools: they exec node/docker, so never run them.
NO_META = {
    "src/agentic/chrome-devtools/serve.mcp.sh",
    "src/agentic/sonarqube/serve.mcp.sh",
}

# A skill's own `name: devbot:<tool>` frontmatter
# is not a routing.
FRONTMATTER = re.compile(r"\A---\r?\n.*?\r?\n---\r?\n", re.S)


def instruction_files() -> list[pathlib.Path]:
    """Every markdown file shown to a model, page assets excluded."""
    return [
        p
        for pattern in CORPUS_GLOBS
        for p in ROOT.glob(pattern)
        if "/assets/" not in p.as_posix()
    ]


def instruction_texts() -> list[str]:
    """Instruction text, frontmatter stripped."""
    return [FRONTMATTER.sub("", p.read_text(errors="ignore")) for p in instruction_files()]


def meta_from(returncode: int, stdout: str) -> dict | None:
    """What the server registers: a clean exit, a name and a description."""
    if returncode != 0 or not stdout.strip():
        return None
    try:
        meta = json.loads(stdout)
    except ValueError:
        return None
    if not isinstance(meta, dict):
        return None
    for key in ("name", "description"):
        if not isinstance(meta.get(key), str) or not meta[key]:
            return None
    return meta


def tool_names() -> tuple[list[tuple[str, pathlib.Path]], set[str]]:
    """(name, script) per registered tool, plus the scripts that describe nothing."""
    found: list[tuple[str, pathlib.Path]] = []
    failed: set[str] = set()
    for script in sorted(ROOT.glob("src/**/*.mcp.sh")):
        rel = script.relative_to(ROOT).as_posix()
        if rel in NO_META:
            continue
        result = subprocess.run(
            ["bash", str(script), "mcp-meta"],
            capture_output=True,
            text=True,
            timeout=60,
            check=False,
        )
        meta = meta_from(result.returncode, result.stdout)
        if meta is None:
            failed.add(rel)
            continue
        found.append((meta["name"], script))
    return found, failed


def routed_forms(name: str) -> re.Pattern:
    """The shapes an instruction uses to send an agent to one tool.

    The trailing guard rejects a sibling: `search` must not match `search-code`,
    which a word boundary alone allows because `-` is a non-word character.
    """
    n = re.escape(name)
    end = r"(?![A-Za-z0-9_-])"
    return re.compile(
        rf"(`{n}`|devbot tool {n}{end}|devbot-tools__{n}{end}"
        rf"|devbot-tools_{n}{end}|devbot:{n}{end})"
    )


class ToolRoutingTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tools, cls.failed = tool_names()
        cls.files = instruction_files()
        cls.texts = instruction_texts()

    def test_every_tool_is_named_in_an_instruction(self):
        self.assertGreaterEqual(len(self.tools), 30, "the tool scan found too few tools")
        self.assertGreaterEqual(len(self.files), 100, "the instruction scan found too few files")
        self.assertTrue(
            any("/src/tools/" in str(script) for _, script in self.tools),
            "the tool scan lost src/tools — no tool there would be checked",
        )
        for anchor in ("/skills/", "/agents/", "/src/tools/"):
            self.assertTrue(
                any(anchor in str(p) for p in self.files),
                f"the instruction scan lost {anchor} — it is no longer searched",
            )
        offenders = [
            str(script.relative_to(ROOT))
            for name, script in self.tools
            if not any(routed_forms(name).search(text) for text in self.texts)
        ]
        self.assertEqual(offenders, [], "these tools are named in no instruction an agent reads")

    def test_every_script_describes_itself(self):
        self.assertEqual(self.failed, set(), "these scripts produced no usable mcp-meta")

    def test_the_known_launchers_exist(self):
        for rel in NO_META:
            self.assertTrue((ROOT / rel).is_file(), f"{rel} is gone")

    def test_the_launchers_cannot_answer_mcp_meta(self):
        """They exec node/docker, so they are never run: they must not answer at all."""
        for rel in NO_META:
            text = (ROOT / rel).read_text(errors="ignore")
            self.assertNotIn("mcp-meta", text, f"{rel} answers mcp-meta; it is a tool")

    def test_a_nonzero_exit_is_not_a_tool(self):
        """The server drops a launcher whose mcp-meta fails, a document or not."""
        doc = '{"name": "x", "description": "y"}'
        self.assertIsNone(meta_from(1, doc))
        self.assertIsNone(meta_from(0, "  "))
        self.assertEqual(meta_from(0, doc)["name"], "x")

    def test_a_document_without_a_name_or_description_is_not_a_tool(self):
        """Registration needs both a name and a description, as the server does."""
        self.assertIsNone(meta_from(0, "[]"))
        self.assertIsNone(meta_from(0, "null"))
        self.assertIsNone(meta_from(0, "{}"))
        self.assertIsNone(meta_from(0, '{"name": 7, "description": "y"}'))
        self.assertIsNone(meta_from(0, '{"name": "x"}'))
        self.assertIsNone(meta_from(0, '{"name": "x", "description": ""}'))

    def test_both_palette_forms_are_recognised(self):
        """opencode names a tool devbot-tools_<name>, claudecode devbot-tools__<name>."""
        self.assertIsNotNone(routed_forms("search").search("devbot-tools_search"))
        self.assertIsNotNone(routed_forms("search").search("mcp__devbot-tools__search"))
        self.assertIsNone(routed_forms("search").search("devbot-tools_search-codebase"))
        self.assertIsNone(routed_forms("search").search("devbot-tools__search-codebase"))

    def test_a_name_does_not_match_a_sibling(self):
        self.assertIsNone(routed_forms("search").search("devbot:search-code"))
        self.assertIsNone(routed_forms("search").search("`devbot tool search-code`"))
        self.assertIsNotNone(routed_forms("search").search("`devbot tool search`"))


if __name__ == "__main__":
    unittest.main()
