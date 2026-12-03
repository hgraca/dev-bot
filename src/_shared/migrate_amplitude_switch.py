#!/usr/bin/env python3
"""Move the amplitude server switch between its 1.26 and 1.27 spellings.

Usage:
  migrate_amplitude_switch.py <config> <up|down>

`up` (1.27.0 — `modules.amplitude` is the only switch):
  - `amplitude.enabled` moves into `modules.amplitude`, `true` AND `false`;
  - an explicit `modules.amplitude` is never overwritten — that is the
    machine's own choice — and the retired key is removed either way.

  The boolean has to move rather than vanish, in both directions. A machine that
  had the server on would lose it to the shipped `false` default; a project that
  said `enabled: false` under a globally enabled server would start inheriting
  `true` the moment its override disappeared.

`down` (a downgrade below 1.27.0 — the old init gates on `amplitude.enabled`):
  - an existing `modules.amplitude` is written back as `amplitude.enabled`, so
    the downgrade restores the opt-in the up half moved. The module key stays:
    it is the module gate below 1.27.0 too.

Comment and formatting preserving: the scanner, the module write and the member
surgery are the ones `reconcile_global_config`, `set_module_flags` and
`rename_codebase_keys` already own, so the accepted file shapes do not drift.
The candidate is parsed back before it replaces the config, and a config whose
`enabled` does not start its own line is refused rather than cut line-wise — a
file this cannot rewrite safely is left byte-identical, never half-edited.

Exit codes:
  0 — MOVED/REMOVED/RESTORED/UNCHANGED lines on stdout
  1 — error: bad usage, unreadable/unparseable file, or a rewrite that does not
      carry the requested shape
"""

import os
import sys
import tempfile

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from read_jsonc import load_jsonc  # noqa: E402
from reconcile_global_config import (  # noqa: E402
    _object_props,
    _skip_ws_comments,
)
from rename_codebase_keys import _without_member  # noqa: E402
from set_module_flags import (  # noqa: E402
    _existing_flag,
    _indent_of,
    _insert_member,
    _set_flag,
)

MODULE = "amplitude"
RETIRED = "enabled"


def _amplitude_object(text):
    """(props, close) of the top-level `amplitude` object, or None."""
    root = _skip_ws_comments(text, 0)
    if root >= len(text) or text[root] != "{":
        raise ValueError("config is not a JSON object")
    props, close = _object_props(text, root + 1)
    amp = next((p for p in props if p["key"] == MODULE), None)
    if amp is None:
        return None, root, props, close
    if text[amp["value_start"]] != "{":
        raise ValueError('"%s" is not an object' % MODULE)
    members, aclose = _object_props(text, amp["value_start"] + 1)
    return (members, amp, aclose), root, props, close


def _enabled_member(text):
    """The `amplitude.enabled` property of a config, or None when absent."""
    found, _root, _props, _close = _amplitude_object(text)
    if found is None:
        return None
    members, _amp, _aclose = found
    member = next((m for m in members if m["key"] == RETIRED), None)
    if member is None:
        return None
    key_at = text.rfind('"%s"' % RETIRED, member["line_start"], member["value_start"])
    if key_at < 0 or text[member["line_start"] : key_at].strip():
        raise ValueError('"%s.%s" does not start its own line' % (MODULE, RETIRED))
    return member


def _set_amplitude_enabled(text, value):
    """Write `amplitude.enabled` as a boolean, creating the object if needed."""
    literal = "true" if value else "false"
    found, root, root_props, root_close = _amplitude_object(text)
    root_indent = _indent_of(text, root)

    if found is None:
        member = '"%s": {\n%s  "%s": %s\n%s}' % (
            MODULE,
            root_indent,
            RETIRED,
            literal,
            root_indent,
        )
        return (
            _insert_member(text, root_props, root, root_close, member, root_indent),
            True,
        )

    members, amp, aclose = found
    existing = next((m for m in members if m["key"] == RETIRED), None)
    if existing is not None:
        return text, False
    indent = _indent_of(text, amp["value_start"])
    return (
        _insert_member(
            text,
            members,
            amp["value_start"],
            aclose,
            '"%s": %s' % (RETIRED, literal),
            indent,
        ),
        True,
    )


def _up(text):
    notes = []
    member = _enabled_member(text)
    if member is None:
        return text, notes

    raw = text[member["value_start"] : member["value_end"]].strip()
    if raw not in ("true", "false"):
        raise ValueError('"%s.%s" is not a boolean' % (MODULE, RETIRED))
    value = raw == "true"
    move = _existing_flag(text, MODULE) is None

    text = _without_member(text, member)
    if move:
        text, _changed = _set_flag(text, MODULE, value)
        notes.append(
            "MOVED %s.%s=%s -> modules.%s" % (MODULE, RETIRED, raw, MODULE)
        )
    else:
        notes.append("KEPT modules.%s (the config names it already)" % MODULE)
        notes.append("REMOVED %s.%s (%s)" % (MODULE, RETIRED, raw))

    return text, notes


def _down(text):
    """Write `modules.amplitude` back as `amplitude.enabled`."""
    notes = []
    if _enabled_member(text) is not None:
        return text, notes

    raw = _existing_flag(text, MODULE)
    if raw not in ("true", "false"):
        return text, notes

    value = raw == "true"
    text, _changed = _set_amplitude_enabled(text, value)
    notes.append("RESTORED %s.%s=%s from modules.%s" % (MODULE, RETIRED, raw, MODULE))
    return text, notes


def _check(path, direction):
    parsed = load_jsonc(path)
    amplitude = parsed.get(MODULE)
    modules = parsed.get("modules")
    if modules is not None and not isinstance(modules, dict):
        raise ValueError("the rewrite left a non-object modules map")
    if direction == "up":
        if isinstance(amplitude, dict) and RETIRED in amplitude:
            raise ValueError("the rewrite kept %s.%s" % (MODULE, RETIRED))
        if (modules or {}).get(MODULE) not in (True, False):
            raise ValueError("modules.%s is not a boolean after the move" % MODULE)
    else:
        if not isinstance(amplitude, dict) or not isinstance(
            amplitude.get(RETIRED), bool
        ):
            raise ValueError("%s.%s is not a boolean after the restore" % (MODULE, RETIRED))


def main():
    if len(sys.argv) != 3 or sys.argv[2] not in ("up", "down"):
        print("Usage: %s <config> <up|down>" % sys.argv[0], file=sys.stderr)
        return 1
    path = os.path.realpath(sys.argv[1])
    direction = sys.argv[2]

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

    if not notes or rewritten == text:
        print("UNCHANGED no %s switch to migrate" % MODULE)
        return 0

    try:
        mode = os.stat(path).st_mode & 0o7777
        fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".devbot-amplitude-")
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write(rewritten)
        os.chmod(tmp, mode)
    except OSError as exc:
        print("ERROR: cannot write beside %s: %s" % (path, exc), file=sys.stderr)
        return 1

    try:
        _check(tmp, direction)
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
