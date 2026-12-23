#!/usr/bin/env python3
"""Seed (and retire) the SigNoz MCP endpoint in the global config.

Usage:
  migrate_signoz_mcp_url.py <config> <up|down>

The endpoint stopped being a literal in the module's manifest: the server runs
inside our own SigNoz stack, so where it lives is deployment configuration — the
kind that belongs in `.devbot.global.jsonc`, seeded here, and overridable per
project with the same node.

`up` (1.28.0):
  - adds `"signoz": { "mcp_url": "<default>" }` when the config has neither;
  - adds only `mcp_url` to an existing `signoz` node;
  - never overwrites a value the machine already set — that is its own choice.

`down` (a downgrade below 1.28.0, whose manifest carries the literal again):
  - removes `signoz.mcp_url` **only** when it still holds the seeded default, so
    a machine that pointed it elsewhere keeps its endpoint;
  - drops the `signoz` node itself once nothing is left in it.

Comment and formatting preserving: the scanner, the member insert and the member
surgery are the ones `reconcile_global_config`, `set_module_flags` and
`rename_codebase_keys` already own, so the accepted file shapes do not drift.
The candidate is parsed back before it replaces the config; a file this cannot
rewrite safely is left byte-identical, never half-edited.

Exit codes:
  0 — SEEDED/ADDED/REMOVED/UNCHANGED lines on stdout
  1 — error: bad usage, unreadable/unparseable file, or a rewrite that does not
      carry the requested value
"""

import json
import os
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from read_jsonc import load_jsonc  # noqa: E402
from reconcile_global_config import _object_props, _skip_ws_comments  # noqa: E402
from rename_codebase_keys import _without_member  # noqa: E402
from set_module_flags import _indent_of, _insert_member  # noqa: E402

NODE = "signoz"
MEMBER = "mcp_url"
DEFAULT = "https://signoz-mcp.internal.example/mcp"


def _root_props(text):
    """The top-level object's props and its closing-brace index."""
    root = _skip_ws_comments(text, 0)
    if root >= len(text) or text[root] != "{":
        raise ValueError("config is not a JSON object")
    return _object_props(text, root + 1)


def _read(text):
    """Parse the document the way every other config reader would."""
    with tempfile.NamedTemporaryFile("w", suffix=".jsonc", delete=False) as f:
        f.write(text)
        path = f.name
    try:
        return load_jsonc(path)
    finally:
        os.unlink(path)


def _current(data):
    node = data.get(NODE)
    if isinstance(node, dict):
        value = node.get(MEMBER)
        if isinstance(value, str) and value.strip():
            return value
        return ""
    return ""


def _seed(text, data):
    props, close = _root_props(text)
    node_prop = next((p for p in props if p["key"] == NODE), None)

    if node_prop is None:
        member = (
            '"%s": {\n%s  "%s": "%s"\n%s}'
            % (NODE, "  ", MEMBER, DEFAULT, "  ")
        )
        # The root's own brace, not the first `{` in the file: a leading comment
        # may carry one, and inserting there produces text that does not parse.
        root = _skip_ws_comments(text, 0)
        return _insert_member(text, props, root, close, member, ""), "SEEDED"

    if text[node_prop["value_start"]] != "{":
        raise ValueError("'%s' is not an object — refusing to rewrite it" % NODE)

    node_open = node_prop["value_start"]
    inner, inner_close = _object_props(text, node_open + 1)
    existing = next((p for p in inner if p["key"] == MEMBER), None)
    if existing is not None:
        # Reaching here means the value is "unset" everywhere else — `""`,
        # `null`, `false`, a number, or whitespace, all of which
        # resolve_setting/`_current` read as no endpoint. Leaving any of them is
        # leaving the install without one, so replace the member's value.
        return (
            text[: existing["value_start"]] + '"%s"' % DEFAULT + text[existing["value_end"] :],
            "REPLACED",
        )

    parent_indent = _indent_of(text, node_prop["line_start"])
    member = '"%s": "%s"' % (MEMBER, DEFAULT)
    return _insert_member(text, inner, node_open, inner_close, member, parent_indent), "ADDED"


def _retire(text, data):
    node = data.get(NODE)
    if not isinstance(node, dict) or MEMBER not in node:
        return text, "UNCHANGED"
    if node.get(MEMBER) != DEFAULT:
        return text, "UNCHANGED"

    props, close = _root_props(text)
    node_prop = next((p for p in props if p["key"] == NODE), None)
    if node_prop is None:
        return text, "UNCHANGED"
    if text[node_prop["value_start"]] != "{":
        raise ValueError("'%s' is not an object — refusing to rewrite it" % NODE)

    inner, _inner_close = _object_props(text, node_prop["value_start"] + 1)
    member = next((p for p in inner if p["key"] == MEMBER), None)
    if member is None:
        return text, "UNCHANGED"

    # The surgery is line-wise: a member sharing its line with other content
    # would take that content with it. A global config is always pretty-printed,
    # so refusing here beats a rewrite nobody can review.
    if "\n" not in text[: member["line_start"]]:
        raise ValueError("config is written on one line — refusing line-wise surgery")

    text = _without_member(text, member)

    # An empty node is dead weight; a node holding anything else is the user's.
    after = _read(text)
    node_after = after.get(NODE)
    if isinstance(node_after, dict) and not node_after:
        props, _close = _root_props(text)
        node_prop = next((p for p in props if p["key"] == NODE), None)
        if node_prop is not None:
            text = _without_member(text, node_prop)
    return text, "REMOVED"


def main(argv):
    if len(argv) != 3 or argv[2] not in ("up", "down"):
        print("usage: migrate_signoz_mcp_url.py <config> <up|down>", file=sys.stderr)
        return 1
    path, direction = argv[1], argv[2]

    try:
        with open(path, encoding="utf-8-sig") as f:
            text = f.read()
        data = _read(text)
    except (OSError, ValueError, json.JSONDecodeError) as e:
        print("cannot read %s: %s" % (path, e), file=sys.stderr)
        return 1

    try:
        if direction == "up":
            if _current(data):
                print("UNCHANGED %s.%s already set" % (NODE, MEMBER))
                return 0
            new_text, status = _seed(text, data)
        else:
            new_text, status = _retire(text, data)
            if status == "UNCHANGED":
                print("UNCHANGED %s.%s not the shipped default" % (NODE, MEMBER))
                return 0
    except ValueError as e:
        print("cannot migrate %s: %s" % (path, e), file=sys.stderr)
        return 1

    try:
        after = _read(new_text)
    except (ValueError, json.JSONDecodeError) as e:
        print("rewrite of %s does not parse: %s" % (path, e), file=sys.stderr)
        return 1

    if direction == "up":
        if _current(after) != DEFAULT:
            print("rewrite of %s did not carry the endpoint" % path, file=sys.stderr)
            return 1
    elif _current(after):
        print("rewrite of %s kept the endpoint" % path, file=sys.stderr)
        return 1

    # Validate the candidate, then swap it in atomically: `open(path, "w")`
    # truncates the live global config first, so a short write — or a power loss
    # during `devbot update` — would leave it empty or partial. The temp file
    # lives in the same directory (so the rename is atomic on one filesystem)
    # and keeps the config's mode, so a 0600 file stays private.
    directory = os.path.dirname(os.path.abspath(path)) or "."
    fd, tmp = tempfile.mkstemp(dir=directory, prefix=".migrate-signoz.", suffix=".jsonc")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(new_text)
        os.chmod(tmp, os.stat(path).st_mode & 0o777)
        with open(tmp, encoding="utf-8") as f:
            landed = _current(_read(f.read()))
        if landed != (DEFAULT if direction == "up" else ""):
            raise ValueError("the candidate file does not carry the requested value")
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise

    print("%s %s.%s" % (status, NODE, MEMBER))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
