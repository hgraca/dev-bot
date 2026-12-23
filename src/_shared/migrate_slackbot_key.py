#!/usr/bin/env python3
"""Rename the `slackbot` config block to `cronbot` in a JSONC config.

Usage:
  migrate_slackbot_key.py <config> <up|down> [--check]

`--check` validates that the rewrite would parse and carry the target
shape, without touching the file.

`up` (1.34.0 — the module is renamed `cronbot`):
  - a top-level `"slackbot"` member is renamed to `"cronbot"`, keeping its
    value and any trailing comment. The same edit serves a project config's
    task block and the global config's profiles map;
  - a `modules."slackbot"` member is renamed too: module enablement keys on
    the module directory name, so an unmoved key would enable the module.

`down` (a downgrade below 1.34.0):
  - both members are renamed back to `slackbot`.

Comment and formatting preserving: the scanner is the reconciler's
(`reconcile_global_config._object_props`), so the file shapes this accepts are
exactly the ones the reconciler accepts. The candidate is written beside the
config, parsed back, and checked before it replaces the original — a config this
cannot rewrite safely is left byte-identical, never half-edited.

Exit codes:
  0 — `RENAMED ...` / `UNCHANGED` lines on stdout
  1 — error: bad usage, unreadable/unparseable file, both names present, or a
      rewrite that does not parse or does not carry the requested shape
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

LEGACY = "slackbot"
RENAMED = "cronbot"


def _root_props(text):
    root = _skip_ws_comments(text, 0)
    if root >= len(text) or text[root] != "{":
        raise ValueError("config is not a JSON object")
    props, close = _object_props(text, root + 1)
    return props, close


def _rename_member_key(text, member, new_key):
    """Replace just the key text, leaving the value and comment untouched."""
    start, end = member["key_start"], member["key_end"]
    if json.loads(text[start:end]) != member["key"]:
        raise ValueError("cannot locate the key %r" % member["key"])
    return text[:start] + '"%s"' % new_key + text[end:]


def _rename(text, old_key, new_key):
    notes = []
    props, _close = _root_props(text)
    old = next((p for p in props if p["key"] == old_key), None)
    if old is not None:
        if any(p["key"] == new_key for p in props):
            raise ValueError('both "%s" and "%s" are present' % (old_key, new_key))
        text = _rename_member_key(text, old, new_key)
        notes.append("RENAMED %s -> %s" % (old_key, new_key))

    props, _close = _root_props(text)
    modules = next((p for p in props if p["key"] == "modules"), None)
    if modules is not None:
        if text[modules["value_start"] : modules["value_end"]].strip() == "null":
            return text, notes
        if text[modules["value_start"]] != "{":
            raise ValueError('"modules" is not an object')
        members, _mclose = _object_props(text, modules["value_start"] + 1)
        member = next((m for m in members if m["key"] == old_key), None)
        if member is not None:
            if any(m["key"] == new_key for m in members):
                raise ValueError(
                    'modules holds both "%s" and "%s"' % (old_key, new_key)
                )
            text = _rename_member_key(text, member, new_key)
            notes.append("RENAMED modules.%s -> modules.%s" % (old_key, new_key))
    return text, notes


def _up(text):
    return _rename(text, LEGACY, RENAMED)


def _down(text):
    return _rename(text, RENAMED, LEGACY)


def main():
    args = [a for a in sys.argv[1:] if a != "--check"]
    check = len(args) != len(sys.argv) - 1
    if len(args) != 2 or args[1] not in ("up", "down"):
        print("Usage: %s <config> <up|down> [--check]" % sys.argv[0], file=sys.stderr)
        return 1
    path = os.path.realpath(args[0])
    direction = args[1]

    if not os.path.isfile(path):
        print("UNCHANGED no config at %s" % path)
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
        print("UNCHANGED no %s block" % (LEGACY if direction == "up" else RENAMED))
        return 0

    tmp = None
    try:
        mode = os.stat(path).st_mode & 0o7777
        fd, tmp = tempfile.mkstemp(
            dir=os.path.dirname(path), prefix=".migrate-slackbot."
        )
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(rewritten)
        os.chmod(tmp, mode)
        parsed = load_jsonc(tmp)
        wanted, dropped = (
            (RENAMED, LEGACY) if direction == "up" else (LEGACY, RENAMED)
        )
        top = any(n.startswith("RENAMED %s " % dropped) for n in notes)
        mod = any(n.startswith("RENAMED modules.%s " % dropped) for n in notes)
        if dropped in parsed or (
            isinstance(parsed.get("modules"), dict)
            and dropped in parsed["modules"]
        ):
            raise ValueError('"%s" survived the rewrite' % dropped)
        if top and wanted not in parsed:
            raise ValueError('"%s" is absent after the rewrite' % wanted)
        if mod and not (
            isinstance(parsed.get("modules"), dict)
            and wanted in parsed["modules"]
        ):
            raise ValueError('modules."%s" is absent after the rewrite' % wanted)
        if check:
            os.unlink(tmp)
            print("CHECK OK %s" % path)
            return 0
        os.replace(tmp, path)
    except (OSError, ValueError) as exc:
        if tmp is not None and os.path.exists(tmp):
            try:
                os.unlink(tmp)
            except OSError:
                pass
        print("ERROR: %s: %s" % (path, exc), file=sys.stderr)
        return 1

    for note in notes:
        print(note)
    return 0


if __name__ == "__main__":
    sys.exit(main())
