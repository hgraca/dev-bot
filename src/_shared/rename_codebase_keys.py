#!/usr/bin/env python3
"""Rename the legacy `codebase-index` engine keys in a JSONC config.

Usage:
  rename_codebase_keys.py <config> <up|down>

`up` (1.26.0 — the module becomes `opencodebase-index`):
  - a top-level `codebase_index_provider` holding "codebase-index" is rewritten
    to "opencodebase-index";
  - a `modules."codebase-index"` member is renamed to `"opencodebase-index"`,
    keeping its value and any trailing comment.

`down` (a downgrade below 1.26.0):
  - the provider value goes back to "codebase-index";
  - `modules."opencodebase-index"` is renamed back to `"codebase-index"`, except
    when its value is `false` — that is the default the up half writes for a
    machine that never named the module, and below 1.26.0 an absent key means
    enabled, so the member is removed rather than left disabling the engine.

Comment and formatting preserving: the scanner is the reconciler's
(`reconcile_global_config._object_props`), so the file shapes this accepts are
exactly the ones the reconciler accepts. The candidate is written beside the
config, parsed back, and checked before it replaces the original — a config this
cannot rewrite safely is left byte-identical, never half-edited.

Exit codes:
  0 — `RENAMED ...` / `UNCHANGED` lines on stdout
  1 — error: bad usage, unreadable/unparseable file, or a rewrite that does not
      parse or does not carry the requested shape
"""

import json
import os
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from read_jsonc import load_jsonc  # noqa: E402
from reconcile_global_config import (  # noqa: E402
    _object_props,
    _skip_ws_comments,
)

LEGACY = "codebase-index"
RENAMED = "opencodebase-index"
PROVIDER = "codebase_index_provider"


def _root_props(text):
    root = _skip_ws_comments(text, 0)
    if root >= len(text) or text[root] != "{":
        raise ValueError("config is not a JSON object")
    props, close = _object_props(text, root + 1)
    return props, close


def _module_members(text, prop):
    """(members, open, close) of the modules map, or None when it is absent."""
    if text[prop["value_start"]] != "{":
        raise ValueError('"modules" is not an object')
    members, close = _object_props(text, prop["value_start"] + 1)
    return members, prop["value_start"], close


def _without_member(text, member):
    """Cut a property out line-wise, then drop the separator left dangling."""
    if text[member["line_start"] : member["key_start"]].strip():
        raise ValueError('"%s" does not start its own line' % member["key"])
    line_start = member["line_start"]
    end = member["content_end"]
    while end < len(text) and text[end] in " \t":
        end += 1
    if end < len(text) and text[end] == "\n":
        end += 1
    elif end < len(text) and text[end] == ",":
        # Take the comma and the line break, never the next line's indent.
        end += 1
        while end < len(text) and text[end] in " \t":
            end += 1
        if end < len(text) and text[end] == "\n":
            end += 1
    text = text[:line_start] + text[end:]

    # Join over the gap: drop a comma that now precedes the closing brace.
    before = line_start - 1
    while before >= 0 and text[before] in " \t\r\n":
        before -= 1
    after = line_start
    while after < len(text) and text[after] in " \t\r\n":
        after += 1
    if before >= 0 and after < len(text) and text[before] == "," and text[after] == "}":
        text = text[:before] + text[before + 1 :]
    return text


def _rename_member_key(text, member, new_key):
    """Replace just the key text, leaving the value and comment untouched."""
    start, end = member["key_start"], member["key_end"]
    if json.loads(text[start:end]) != member["key"]:
        raise ValueError("cannot locate the key %r" % member["key"])
    return text[:start] + '"%s"' % new_key + text[end:]



def _up(text):
    notes = []
    props, _close = _root_props(text)
    modules = next((p for p in props if p["key"] == "modules"), None)
    if modules is not None:
        members, _open, _mclose = _module_members(text, modules)
        legacy = next((m for m in members if m["key"] == LEGACY), None)
        if legacy is not None:
            if any(m["key"] == RENAMED for m in members):
                raise ValueError(
                    'both "%s" and "%s" are present' % (LEGACY, RENAMED)
                )
            text = _rename_member_key(text, legacy, RENAMED)
            notes.append("RENAMED modules.%s -> modules.%s" % (LEGACY, RENAMED))

    props, _close = _root_props(text)
    provider = next((p for p in props if p["key"] == PROVIDER), None)
    if provider is not None:
        value = text[provider["value_start"] : provider["value_end"]].strip()
        if value == '"%s"' % LEGACY:
            text = (
                text[: provider["value_start"]]
                + '"%s"' % RENAMED
                + text[provider["value_end"] :]
            )
            notes.append("RENAMED %s %s -> %s" % (PROVIDER, LEGACY, RENAMED))
    return text, notes


def _down(text):
    notes = []
    props, _close = _root_props(text)
    provider = next((p for p in props if p["key"] == PROVIDER), None)
    if provider is not None:
        value = text[provider["value_start"] : provider["value_end"]].strip()
        if value == '"%s"' % RENAMED:
            text = (
                text[: provider["value_start"]]
                + '"%s"' % LEGACY
                + text[provider["value_end"] :]
            )
            notes.append("RENAMED %s %s -> %s" % (PROVIDER, RENAMED, LEGACY))

    props, _close = _root_props(text)
    modules = next((p for p in props if p["key"] == "modules"), None)
    if modules is not None:
        members, _open, _mclose = _module_members(text, modules)
        member = next((m for m in members if m["key"] == RENAMED), None)
        if member is not None:
            if any(m["key"] == LEGACY for m in members):
                raise ValueError(
                    'both "%s" and "%s" are present' % (RENAMED, LEGACY)
                )
            value = text[member["value_start"] : member["value_end"]].strip()
            if value == "false":
                text = _without_member(text, member)
                notes.append("REMOVED modules.%s=false (the 1.26.0 default)" % RENAMED)
            else:
                text = _rename_member_key(text, member, LEGACY)
                notes.append("RENAMED modules.%s -> modules.%s" % (RENAMED, LEGACY))
    return text, notes


def main():
    if len(sys.argv) != 3 or sys.argv[2] not in ("up", "down"):
        print("Usage: %s <config> <up|down>" % sys.argv[0], file=sys.stderr)
        return 1
    path = os.path.realpath(sys.argv[1])
    direction = sys.argv[2]

    if not os.path.isfile(path):
        print("UNCHANGED no global config at %s" % path)
        return 0
    try:
        with open(path, encoding="utf-8-sig") as fh:
            text = fh.read()
    except OSError as exc:
        print("ERROR: cannot read %s: %s" % (path, exc), file=sys.stderr)
        return 1

    try:
        rewritten, notes = _up(text) if direction == "up" else _down(text)
    except ValueError as exc:
        print("ERROR: %s: %s" % (path, exc), file=sys.stderr)
        return 1

    if not notes:
        print("UNCHANGED no legacy %s keys" % LEGACY)
        return 0

    try:
        mode = os.stat(path).st_mode & 0o7777
        fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".devbot-codebase-")
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(rewritten)
        os.chmod(tmp, mode)
    except OSError as exc:
        print("ERROR: cannot write beside %s: %s" % (path, exc), file=sys.stderr)
        return 1

    try:
        parsed = load_jsonc(tmp)
        provider = parsed.get(PROVIDER)
        wanted = RENAMED if direction == "up" else LEGACY
        if provider is not None and provider not in (wanted, "codebase-memory"):
            raise ValueError("%s is %r after the rewrite" % (PROVIDER, provider))
        modules = parsed.get("modules")
        if modules is None:
            modules = {}
        if not isinstance(modules, dict):
            raise ValueError("rewritten config has no modules map")
        if RENAMED in modules and LEGACY in modules:
            raise ValueError("both module keys present after the rewrite")
    except (OSError, ValueError) as exc:
        os.unlink(tmp)
        print("ERROR: %s: %s" % (path, exc), file=sys.stderr)
        return 1

    try:
        os.replace(tmp, path)
    except OSError as exc:
        os.unlink(tmp)
        print("ERROR: cannot replace %s: %s" % (path, exc), file=sys.stderr)
        return 1

    for note in notes:
        print(note)
    return 0


if __name__ == "__main__":
    sys.exit(main())
