#!/usr/bin/env python3
"""OpenCode 2.x config edits for the opencode-v2 harness.

The v1 helpers under src/_shared/ write the v1 shapes (`plugin`, `mcp.<name>`,
`permission.<tool>`). V2 renamed all of them, so this module carries its own
edits instead of teaching the shared scripts a second schema.

Every edit is a textual splice, not a load-and-dump: opencode.jsonc is seeded
once and then belongs to the project, and re-serialising it would drop the
comments and reorder the keys a user added. Output is byte-stable, so a reinit
that changes nothing writes nothing.

Usage:
  v2config.py get <config> <dotted.path>
  v2config.py has-legacy <config>
  v2config.py upsert-plugin <config> <spec>
  v2config.py remove-plugin <config> <spec>
  v2config.py remove-tui-plugin <tui.json> <spec>
  v2config.py merge-mcp <config> <key> <def-json>
  v2config.py remove-mcp <config> <key>
  v2config.py ensure-external-directory <config>
  v2config.py set-default-agent <config> <agent>
  v2config.py upsert-agent-model <config> <agent> <model>
"""

import json
import os
import sys
import tempfile

# init.sh exports this (`_v2`), but the mcp-sync plugin spawns this helper from
# the running host with an inherited, unrelated environment — there the import
# used to fail and every write died silently. Fall back to the checkout's own
# src/_shared (this file lives at src/harnesses/opencode-v2/lib/).
_SHARED = os.environ.get("V2_SHARED_DIR", "")
if not _SHARED:
    _SHARED = os.path.abspath(
        os.path.join(os.path.dirname(__file__), "..", "..", "..", "_shared")
    )
if _SHARED:
    sys.path.insert(0, _SHARED)


def load(path):
    from read_jsonc import load_jsonc  # type: ignore

    return load_jsonc(path)


def read(path):
    with open(path) as handle:
        return handle.read()


def write(path, text):
    # A unique name: two writers editing the same config must not be able to
    # delete each other's candidate when one of them fails to validate.
    directory = os.path.dirname(os.path.abspath(path))
    fd, tmp = tempfile.mkstemp(dir=directory, prefix=os.path.basename(path) + ".", suffix=".tmp")
    try:
        with os.fdopen(fd, "w") as handle:
            handle.write(text)
        load(tmp)  # never replace the config with something unparseable
        try:
            mode = os.stat(path).st_mode
        except OSError:
            mode = None
        if mode is not None:
            os.chmod(tmp, mode)
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


# ── scanning ──────────────────────────────────────────────────────────────────


def _skip(text, i):
    """Advance past a string literal (honouring escapes) or a JSONC comment."""
    if text[i] == '"':
        i += 1
        while i < len(text):
            if text[i] == "\\":
                i += 2
                continue
            if text[i] == '"':
                return i + 1
            i += 1
        return i
    if text[i:i + 2] == "//":
        j = text.find("\n", i)
        return len(text) if j == -1 else j
    if text[i:i + 2] == "/*":
        j = text.find("*/", i + 2)
        return len(text) if j == -1 else j + 2
    return i


def _container_end(text, i):
    """Index of the closer matching the opener at `i`, or -1."""
    opener = text[i]
    closer = "}" if opener == "{" else "]"
    depth = 0
    while i < len(text):
        ch = text[i]
        if ch == '"' or text[i:i + 2] in ("//", "/*"):
            i = _skip(text, i)
            continue
        if ch == opener:
            depth += 1
        elif ch == closer:
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1


def _value_end(text, i):
    """Exclusive end of the value starting at `i`."""
    if text[i] in "{[":
        end = _container_end(text, i)
        return len(text) if end == -1 else end + 1
    while i < len(text):
        ch = text[i]
        if ch == '"' or text[i:i + 2] in ("//", "/*"):
            i = _skip(text, i)
            continue
        if ch in ",}]\n":
            break
        i += 1
    return i


def _lines(text, open_i, close_i):
    """Yield (key, value_start, value_end) for each direct member of an object."""
    i = open_i + 1
    while i < close_i:
        ch = text[i]
        if ch.isspace() or ch == ",":
            i += 1
            continue
        if ch != '"':
            i = _value_end(text, i)
            continue
        key_end = _skip(text, i)
        j = key_end
        while j < close_i and text[j].isspace():
            j += 1
        if j >= close_i or text[j] != ":":
            i = key_end
            continue
        j += 1
        while j < close_i and text[j].isspace():
            j += 1
        if j >= close_i:
            return
        value_end = _value_end(text, j)
        yield text[i + 1:key_end - 1], j, value_end
        i = value_end


def _root(text):
    open_i = text.find("{")
    if open_i == -1:
        raise SystemExit("ERROR: config has no root object")
    close_i = _container_end(text, open_i)
    if close_i == -1:
        raise SystemExit("ERROR: config root object is unterminated")
    return open_i, close_i


def _member(text, open_i, close_i, key):
    for name, start, end in _lines(text, open_i, close_i):
        if name == key:
            return start, end
    return None


def _member_container(text, open_i, close_i, key, opener):
    span = _member(text, open_i, close_i, key)
    if not span:
        return None
    if text[span[0]] != opener:
        return None
    close = _container_end(text, span[0])
    return (span[0], close) if close != -1 else None


def _array_items(text, open_i, close_i):
    i = open_i + 1
    while i < close_i:
        if text[i].isspace() or text[i] == ",":
            i += 1
            continue
        start = i
        end = _value_end(text, i)
        yield start, end
        i = end


def _line_indent(text, index):
    start = text.rfind("\n", 0, index) + 1
    indent = ""
    for ch in text[start:index]:
        if ch in " \t":
            indent += ch
        else:
            break
    return indent


# ── insert / remove ───────────────────────────────────────────────────────────


def _last_significant(text, start, end):
    """Index of the last character in [start, end) outside strings, comments and whitespace."""
    i, last = start, -1
    while i < end:
        char = text[i]
        if char == '"' or text.startswith("//", i) or text.startswith("/*", i):
            nxt = _skip(text, i)
            if nxt > end:
                break
            if char == '"':
                last = nxt - 1
            i = nxt if nxt > i else i + 1
            continue
        if not char.isspace():
            last = i
        i += 1
    return last


def _insert(text, span, entry):
    open_i, close_i = span
    close_indent = _line_indent(text, close_i)
    if text[open_i + 1:close_i].strip() == "":
        # Replace the container's inner whitespace wholesale: appending into it
        # would leave a blank line behind, one more on every reinit.
        child = close_indent + "  "
        return (
            text[:open_i + 1]
            + "\n"
            + child
            + entry
            + "\n"
            + close_indent
            + text[close_i:]
        )
    i = _last_significant(text, open_i + 1, close_i)
    if i <= open_i:
        # Comments only: there is no member to hang a separator on, and the
        # comments are the container's whole content — keep them.
        child = close_indent + "  "
        inner = text[open_i + 1:close_i].rstrip()
        return text[:open_i + 1] + inner + "\n" + child + entry + "\n" + close_indent + text[close_i:]
    if text[i] != ",":
        # A JSONC trailing comma is already the separator; writing a second one
        # corrupts the file. Either way the comma goes immediately after the
        # value, never after a comment that trails it.
        text = text[:i + 1] + "," + text[i + 1:]
        close_i += 1
    tail = close_i
    while tail > open_i + 1 and text[tail - 1].isspace():
        tail -= 1
    return text[:tail] + "\n" + close_indent + "  " + entry + "\n" + close_indent + text[close_i:]


def _line_start(text, index):
    """Index just after the newline, when `index` is preceded only by indent."""
    nl = text.rfind("\n", 0, index)
    if nl != -1 and text[nl + 1:index].strip() == "":
        return nl + 1
    return index


def _cut(text, start, end):
    """Remove [start, end) plus one adjoining comma, keeping the file valid."""
    j = end
    while j < len(text) and text[j] in " \t":
        j += 1
    if j < len(text) and text[j] == ",":
        # Member has a successor: drop it together with the following comma and
        # newline, and its own indentation, so the next member keeps its own.
        k = j + 1
        while k < len(text) and text[k] in " \t":
            k += 1
        if k < len(text) and text[k] == "\n":
            k += 1
        return text[:_line_start(text, start)] + text[k:]
    # Last member: drop the preceding comma instead.
    k = start - 1
    while k >= 0 and text[k].isspace():
        k -= 1
    if k >= 0 and text[k] == ",":
        return text[:k] + text[end:]
    # Sole member: drop its line and the newline it leaves behind, or the
    # container keeps a blank line for every removal.
    rest = text[end:]
    if rest.startswith("\n"):
        rest = rest[1:]
    return text[:_line_start(text, start)] + rest


# ── commands ──────────────────────────────────────────────────────────────────


def cmd_get(path, dotted):
    value = load(path)
    for part in dotted.split("."):
        if not isinstance(value, dict) or part not in value:
            return 1
        value = value[part]
    print(json.dumps(value))
    return 0


def cmd_has_legacy(path):
    cfg = load(path)
    legacy = [k for k in ("plugin", "permission", "agent", "provider") if k in cfg]
    mcp = cfg.get("mcp")
    if isinstance(mcp, dict) and mcp and "servers" not in mcp:
        legacy.append("mcp")
    if legacy:
        print(" ".join(legacy))
        return 0
    return 1


def cmd_upsert_plugin(path, spec):
    cfg = load(path)
    for entry in cfg.get("plugins") or []:
        if entry == spec or (isinstance(entry, dict) and entry.get("package") == spec):
            return 0
    text = read(path)
    open_i, close_i = _root(text)
    span = _member_container(text, open_i, close_i, "plugins", "[")
    if not span:
        raise SystemExit("ERROR: no top-level 'plugins' array")
    write(path, _insert(text, span, json.dumps(spec)))
    return 0


def _remove_string_from_array(path, key, spec):
    text = read(path)
    open_i, close_i = _root(text)
    span = _member_container(text, open_i, close_i, key, "[")
    if not span:
        return 1
    for start, end in _array_items(text, span[0], span[1]):
        try:
            if json.loads(text[start:end]) == spec:
                write(path, _cut(text, start, end))
                return 0
        except Exception:
            continue
    return 1


def cmd_remove_plugin(path, spec):
    return _remove_string_from_array(path, "plugins", spec)


# The v1 harness seeded project TUI plugins into tui.json's singular `plugin`
# array. v2 reads no project-local client config, but 2.3 still applies the file,
# so the v1 entries have to be retired rather than left to re-declare plugins
# this host rejects.
def cmd_remove_tui_plugin(path, spec):
    return _remove_string_from_array(path, "plugin", spec)


def cmd_merge_mcp(path, key, definition):
    cfg = load(path)
    if key in ((cfg.get("mcp") or {}).get("servers") or {}):
        return 0
    text = read(path)
    open_i, close_i = _root(text)
    mcp_span = _member_container(text, open_i, close_i, "mcp", "{")
    if not mcp_span:
        # Older seeds may predate the mcp block entirely — build it.
        body = '"mcp": {\n    "servers": {\n      "%s": %s\n    }\n  }' % (key, definition)
        write(path, _insert(text, (open_i, close_i), body))
        return 0
    servers = _member_container(text, mcp_span[0], mcp_span[1], "servers", "{")
    if not servers:
        body = '"servers": {\n      "%s": %s\n    }' % (key, definition)
        write(path, _insert(text, mcp_span, body))
        return 0
    write(path, _insert(text, servers, '"%s": %s' % (key, definition)))
    return 0


def cmd_merge_mcps(path, entries_json):
    """merge-mcp for a whole set, in one process.

    Prints the keys it added, one per line; a server already present is left
    alone (merge-mcp is insert-only) and not printed. The compact separators
    keep the written text identical to a `jq -c` definition passed on argv.

    Each entry is applied on its own: one unreadable config must not stop the
    rest of the set from being registered. Returns (added, failed) — the caller
    prints `failed` and exits non-zero, because a key missing from stdout alone
    is indistinguishable from a server that was already registered.
    """
    entries = json.loads(entries_json)
    added, failed = [], []
    for key, definition in entries.items():
        try:
            cfg = load(path)
            if key in ((cfg.get("mcp") or {}).get("servers") or {}):
                continue
            cmd_merge_mcp(
                path,
                key,
                json.dumps(definition, separators=(",", ":"), ensure_ascii=False),
            )
        except Exception as exc:
            failed.append("%s: %s" % (key, exc))
            continue
        added.append(key)
    return added, failed


def cmd_remove_mcp(path, key):
    text = read(path)
    open_i, close_i = _root(text)
    mcp_span = _member_container(text, open_i, close_i, "mcp", "{")
    if not mcp_span:
        return 1
    servers = _member_container(text, mcp_span[0], mcp_span[1], "servers", "{")
    if not servers:
        return 1
    for name, start, end in _lines(text, servers[0], servers[1]):
        if name == key:
            # Rewind to the key's opening quote so the comma logic sees it.
            key_at = text.rfind('"%s"' % key, servers[0], start + 1)
            write(path, _cut(text, key_at if key_at != -1 else start, end))
            return 0
    return 1


def cmd_ensure_external_directory(path):
    """Deny-first with /tmp/** allowed — the v2 form of v1's permission block.

    V2 allows external directories by default, so the catch-all deny is what
    restores v1's behaviour. Rules are ordered and the last match wins, so the
    deny has to precede the allow.
    """
    cfg = load(path)
    rules = cfg.get("permissions") or []

    def has(action, resource, effect):
        return any(
            isinstance(r, dict)
            and r.get("action") == action
            and r.get("resource") == resource
            and r.get("effect") == effect
            for r in rules
        )

    missing = []
    if not has("external_directory", "*", "deny"):
        missing.append({"action": "external_directory", "resource": "*", "effect": "deny"})
    if not has("external_directory", "/tmp/**", "allow"):
        missing.append({"action": "external_directory", "resource": "/tmp/**", "effect": "allow"})
    if not missing:
        return 0

    text = read(path)
    open_i, close_i = _root(text)
    span = _member_container(text, open_i, close_i, "permissions", "[")
    if not span:
        raise SystemExit("ERROR: no top-level 'permissions' array")
    # Reverse so each insertion lands in list order.
    for rule in reversed(missing):
        text = _insert(text, span, json.dumps(rule))
        open_i, close_i = _root(text)
        span = _member_container(text, open_i, close_i, "permissions", "[")
    write(path, text)
    print("1")
    return 0


def cmd_set_mcp_disabled(path, key, value):
    """Set mcp.servers.<key>.disabled, preserving the rest of the file.

    Prints `1` when it wrote the value and `0` when the file already held it, so
    a caller can log a real write instead of one that never happened (audit-02
    N4: mcp-sync logged `disabled=false → config` for entries it never touched).
    Exit codes are unchanged: 0 the file now holds the wanted value, 2 this
    config does not declare the server (a global server the project file must
    not own), 1 the file could not be understood.
    """
    want = value == "true"
    cfg = load(path)
    servers = ((cfg.get("mcp") or {}).get("servers")) or {}
    if key not in servers:
        return 2
    if bool(servers[key].get("disabled", False)) == want:
        print("0")
        return 0
    text = read(path)
    open_i, close_i = _root(text)
    mcp_span = _member_container(text, open_i, close_i, "mcp", "{")
    if not mcp_span:
        return 1
    servers_span = _member_container(text, mcp_span[0], mcp_span[1], "servers", "{")
    if not servers_span:
        return 1
    entry = _member(text, servers_span[0], servers_span[1], key)
    if not entry or text[entry[0]] != "{":
        return 1
    value_close = _container_end(text, entry[0])
    if value_close == -1:
        return 1
    existing = _member(text, entry[0], value_close, "disabled")
    literal = "true" if want else "false"
    if existing:
        key_at = text.rfind('"disabled"', entry[0], existing[0] + 1)
        if key_at == -1:
            return 1
        write(path, text[:key_at] + '"disabled": ' + literal + text[existing[1]:])
    else:
        write(path, _insert(text, (entry[0], value_close), '"disabled": ' + literal))
    print("1")
    return 0


def cmd_ensure_mcp_cwd(path, directory):
    """Pin `cwd` on every local MCP server.

    V2 spawns a local server outside the project directory, so a command that
    references a relative path (`.opencode/tools-mcp-serve.sh`) exits 127.
    Entries carried over from a v1 config never went through the registration
    path that sets this, so reconcile them explicitly.
    """
    changed = 0
    while True:
        cfg = load(path)
        servers = ((cfg.get("mcp") or {}).get("servers")) or {}
        target = next(
            (
                name
                for name, entry in servers.items()
                if isinstance(entry, dict) and entry.get("type") == "local" and not entry.get("cwd")
            ),
            None,
        )
        if target is None:
            break
        text = read(path)
        open_i, close_i = _root(text)
        mcp_span = _member_container(text, open_i, close_i, "mcp", "{")
        if not mcp_span:
            break
        servers_span = _member_container(text, mcp_span[0], mcp_span[1], "servers", "{")
        if not servers_span:
            break
        entry = _member(text, servers_span[0], servers_span[1], target)
        if not entry or text[entry[0]] != "{":
            break
        close = _container_end(text, entry[0])
        if close == -1:
            break
        write(path, _insert(text, (entry[0], close), '"cwd": %s' % json.dumps(directory)))
        changed += 1
    print(changed)
    return 0


def cmd_set_default_agent(path, agent):
    text = read(path)
    open_i, close_i = _root(text)
    span = _member(text, open_i, close_i, "default_agent")
    if span:
        key_at = text.rfind('"default_agent"', open_i, span[0] + 1)
        if key_at == -1:
            return 1
        write(path, text[:key_at] + '"default_agent": %s' % json.dumps(agent) + text[span[1]:])
        return 0
    write(path, text[:open_i + 1] + '\n  "default_agent": %s,' % json.dumps(agent) + text[open_i + 1:])
    return 0


def cmd_upsert_agent_model(path, agent, model):
    """Add `agents.<agent>` with a model pin when the config has no entry for it.

    Prints `1` when it inserted the entry and `0` when the agent was already
    declared; both exit 0, so a caller that reports what it did reads the
    stdout. Additions only: a declared entry wins, with or without a model. A
    config that has no `agents` object gets one built around the entry.
    """
    cfg = load(path)
    if agent in (cfg.get("agents") or {}):
        print("0")
        return 0
    text = read(path)
    open_i, close_i = _root(text)
    span = _member_container(text, open_i, close_i, "agents", "{")
    entry = "%s: { \"model\": %s }" % (json.dumps(agent), json.dumps(model))
    if not span:
        # An older seed may carry no `agents` block at all — build it.
        write(path, _insert(text, (open_i, close_i), '"agents": { %s }' % entry))
        print("1")
        return 0
    write(path, _insert(text, span, entry))
    print("1")
    return 0


def main(argv):
    if len(argv) < 3:
        print(__doc__, file=sys.stderr)
        return 2
    cmd, path = argv[1], argv[2]
    rest = argv[3:]
    if cmd == "get":
        return cmd_get(path, rest[0])
    if cmd == "has-legacy":
        return cmd_has_legacy(path)
    if cmd == "upsert-plugin":
        return cmd_upsert_plugin(path, rest[0])
    if cmd == "remove-plugin":
        return cmd_remove_plugin(path, rest[0])
    if cmd == "remove-tui-plugin":
        return cmd_remove_tui_plugin(path, rest[0])
    if cmd == "merge-mcp":
        return cmd_merge_mcp(path, rest[0], rest[1])
    if cmd == "merge-mcps":
        added, failed = cmd_merge_mcps(path, rest[0])
        for key in added:
            print(key)
        for line in failed:
            print("ERROR: could not register %s" % line, file=sys.stderr)
        return 1 if failed else 0
    if cmd == "remove-mcp":
        return cmd_remove_mcp(path, rest[0])
    if cmd == "ensure-external-directory":
        return cmd_ensure_external_directory(path)
    if cmd == "set-mcp-disabled":
        return cmd_set_mcp_disabled(path, rest[0], rest[1])
    if cmd == "ensure-mcp-cwd":
        return cmd_ensure_mcp_cwd(path, rest[0])
    if cmd == "set-default-agent":
        return cmd_set_default_agent(path, rest[0])
    if cmd == "upsert-agent-model":
        return cmd_upsert_agent_model(path, rest[0], rest[1])
    print("ERROR: unknown command %s" % cmd, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
