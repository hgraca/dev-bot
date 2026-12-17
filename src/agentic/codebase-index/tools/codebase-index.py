#!/usr/bin/env python3
"""codebase-index — one vocabulary over two interchangeable code engines.

The selected engine is `codebase_index_provider` in the global config:
`codebase-memory` (tree-sitter graph, the default) or `opencodebase-index`
(Ollama embeddings). Every verb below answers on either engine, or returns a
structured `unsupported` envelope — an instruction never has to know which
engine is wired.

Usage: codebase-index.py <verb> [options]

Engines are reached through their own surfaces, never re-implemented here:
  codebase-memory    HTTP MCP at 127.0.0.1:18504/mcp (the index lives on a
                     Docker volume, so only the gateway can read or write it)
  opencodebase-index the package's `cbi` CLI

Exit codes: 0 success (including an `unsupported` envelope) · 1 engine failure · 2 bad usage.
"""

import json
import os
import shlex
import subprocess
import sys
import urllib.error
import urllib.request

DEFAULT_MCP_URL = "http://127.0.0.1:18504/mcp"
DEFAULT_CBI = "npx -y -p opencode-codebase-index cbi"
_HEADERS = {
    "Content-Type": "application/json",
    "Accept": "application/json, text/event-stream",
}
_INIT_TIMEOUT = 10
_CALL_TIMEOUT = 1800

# verb → (positional count, accepted flags)
VERBS = {
    "reindex-codebase": (0, {"project"}),
    "search-codebase": (1, {"project", "limit"}),
    "read-codebase-symbol": (1, {"project"}),
    "trace-codebase-calls": (1, {"project", "direction", "depth"}),
    "report-codebase-status": (0, {"project"}),
    "detect-codebase-changes": (0, {"project", "depth", "direction"}),
    "summarize-codebase-architecture": (0, {"project", "aspects"}),
    "query-codebase-graph": (1, {"project", "max-rows"}),
}

UNSUPPORTED_REASON = (
    "the selected engine has no equivalent for this verb; "
    "its own MCP tools remain available"
)


# ── Config ───────────────────────────────────────────────────────────────────

def _shared_dir():
    here = os.path.dirname(os.path.realpath(__file__))
    return os.path.normpath(os.path.join(here, "..", "..", "..", "_shared"))


def _devbot_root():
    """The dev-bot install root, honouring the env override tests and CI use."""
    for name in ("CODEBASE_INDEX_DEV_BOT_ROOT", "DEV_BOT_ROOT"):
        value = os.environ.get(name)
        if value:
            return os.path.normpath(value)
    return os.path.normpath(os.path.join(_shared_dir(), "..", ".."))


def _import_shared(name):
    try:
        if _shared_dir() not in sys.path:
            sys.path.insert(0, _shared_dir())
        return __import__(name)
    except ImportError:  # pragma: no cover — a partial install reads no config
        return None


def provider(project):
    """The selected engine module, with the pre-1.26 alias normalised.

    Global-only, like `_devbot_get_codebase_provider` and the disabled-set gate
    that acts on it: reading a project override here would route a call to an
    engine the harness never wired.
    """
    resolver = _import_shared("resolve_project")
    value = None
    if resolver is not None:
        value = resolver.resolve_setting(
            os.path.join(_devbot_root(), ".devbot.global.jsonc"),
            "",
            "codebase_index_provider",
            None,
        )
    if isinstance(value, str):
        if value == "codebase-index":
            return "opencodebase-index"
        if value in ("opencodebase-index", "codebase-memory"):
            return value
    return "codebase-memory"


def harness_mode(project):
    """The value the engine's `--host` expects for this project's harness."""
    resolver = _import_shared("resolve_project")
    value = None
    if resolver is not None:
        value = resolver.resolve_setting(
            os.path.join(_devbot_root(), ".devbot.global.jsonc"),
            project,
            "harness",
            "opencode",
        )
    return "claude" if value == "claudecode" else "opencode"


def index_root(project):
    """The directory an engine indexes: <project>/src or <project>/app.

    Mirrors the priming convention the engines already document — a repo root
    is often judged too broad to index as one root, and the code lives in one
    of these two.
    """
    for name in ("src", "app"):
        candidate = os.path.join(project, name)
        if os.path.isdir(candidate):
            return candidate
    return project


# ── Shared helpers ───────────────────────────────────────────────────────────

def _unsupported(verb, selected):
    print(
        json.dumps(
            {
                "status": "unsupported",
                "verb": verb,
                "provider": selected,
                "reason": UNSUPPORTED_REASON,
            },
            indent=2,
        )
    )
    # Exit 0: tools-mcp converts any non-zero exit into an MCP tool error, and the
    # envelope is the answer the agent is meant to read.
    return 0


def _emit(text):
    print(text)
    return 0


# ── codebase-memory: HTTP MCP ────────────────────────────────────────────────

def _mcp_url():
    return os.environ.get("CODEBASE_MEMORY_MCP_URL", DEFAULT_MCP_URL)


def _post(url, payload, session_id=None, timeout=_INIT_TIMEOUT):
    headers = dict(_HEADERS)
    if session_id:
        headers["Mcp-Session-Id"] = session_id
    request = urllib.request.Request(
        url, data=json.dumps(payload).encode("utf-8"), headers=headers
    )
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return response.status, response.headers.get("Mcp-Session-Id"), response.read()


def _close_session(url, session_id):
    if not session_id:
        return
    request = urllib.request.Request(
        url, method="DELETE", headers={**_HEADERS, "Mcp-Session-Id": session_id}
    )
    try:
        urllib.request.urlopen(request, timeout=_INIT_TIMEOUT).close()
    except (urllib.error.HTTPError, urllib.error.URLError, OSError):
        pass


def _decode(body):
    """The JSON-RPC object in a response body, SSE-framed or bare."""
    text = body.decode("utf-8", errors="replace").strip()
    if not text:
        return None
    try:
        return json.loads(text)
    except ValueError:
        pass
    for line in reversed([l for l in text.splitlines() if l.startswith("data:")]):
        try:
            return json.loads(line[len("data:"):].strip())
        except ValueError:
            continue
    return None


def mcp_call(tool, arguments, timeout=_CALL_TIMEOUT):
    """Call one gateway tool and return its text payload."""
    url = _mcp_url()
    _, session_id, _ = _post(
        url,
        {
            "jsonrpc": "2.0",
            "id": 1,
            "method": "initialize",
            "params": {
                "protocolVersion": "2024-11-05",
                "capabilities": {},
                "clientInfo": {"name": "codebase-index", "version": "1"},
            },
        },
    )
    try:
        _post(url, {"jsonrpc": "2.0", "method": "notifications/initialized"}, session_id)
        _, _, body = _post(
            url,
            {
                "jsonrpc": "2.0",
                "id": 2,
                "method": "tools/call",
                "params": {"name": tool, "arguments": arguments},
            },
            session_id,
            timeout=timeout,
        )
    finally:
        _close_session(url, session_id)

    message = _decode(body)
    if message is None:
        return {"error": "the gateway returned a body that is not JSON-RPC"}
    if message.get("error"):
        return {"error": "the gateway returned a JSON-RPC error",
                "detail": json.dumps(message["error"])[:500]}
    payload = message.get("result") or {}
    if payload.get("isError"):
        return {"error": "the gateway reported a failed tool call",
                "detail": _text_of(payload)}
    return {"text": _text_of(payload)}


def _text_of(payload):
    content = payload.get("content")
    if isinstance(content, list):
        parts = [c.get("text", "") for c in content if isinstance(c, dict)]
        return "\n".join(p for p in parts if p)
    return json.dumps(payload)


def cbm_project(path):
    """The gateway's project id for a checkout, resolved from its own registry.

    Engines index `src/` or `app/` below a checkout, so the id belongs to that
    root, not the checkout. Exact match on the index root wins, then the most
    specific registered root inside it. A root the registry does not know is an
    error: a guessed slug returns empty results as if clean.
    """
    root = os.path.realpath(index_root(path))
    projects = []
    limit, offset = 200, 0
    while True:
        listed = mcp_call("list_projects", {"limit": limit, "offset": offset})
        if "error" in listed:
            raise LookupError(
                "cannot read the gateway project registry: %s" % listed["error"]
            )
        try:
            entries = json.loads(listed.get("text") or "").get("projects") or []
        except (AttributeError, ValueError):
            raise LookupError("cannot read the gateway project registry")
        projects.extend(entries)
        if len(entries) < limit:
            break
        offset += limit

    for entry in projects:
        if os.path.realpath(entry.get("root_path") or "") == root:
            return entry.get("name")

    best, chosen = "", None
    for entry in projects:
        registered = os.path.realpath(entry.get("root_path") or "")
        if registered.startswith(root.rstrip("/") + "/") and len(registered) > len(best):
            best, chosen = registered, entry.get("name")
    if chosen:
        return chosen
    raise LookupError(
        "no indexed project root at %s — run reindex-codebase first" % root
    )


def cm_dispatch(verb, positional, opts):
    project = os.path.realpath(opts.get("project") or os.getcwd())
    # The gateway sees the host path, not a container-mount path.
    gateway_project = gateway_path(project)

    if verb == "reindex-codebase":
        root = index_root(gateway_project)
        result = mcp_call("index_repository", {"repo_path": root})
        return _emit_or_error(result)

    try:
        target = cbm_project(gateway_project)
    except LookupError as exc:
        print("ERROR: %s" % exc, file=sys.stderr)
        return 1

    if verb == "search-codebase":
        result = mcp_call(
            "search_graph",
            {"project": target, "query": positional[0],
             "limit": opts.get("limit", 20)},
        )
    elif verb == "read-codebase-symbol":
        result = mcp_call(
            "get_code_snippet", {"project": target, "qualified_name": positional[0]}
        )
    elif verb == "trace-codebase-calls":
        result = mcp_call(
            "trace_path",
            {
                "project": target,
                "function_name": positional[0],
                "direction": _direction(opts.get("direction"), "inbound"),
                "depth": opts.get("depth", 3),
            },
        )
    elif verb == "report-codebase-status":
        result = mcp_call("index_status", {"project": target})
    elif verb == "detect-codebase-changes":
        result = mcp_call(
            "detect_changes",
            {
                "project": target,
                "direction": _direction(opts.get("direction"), "inbound"),
                "depth": opts.get("depth", 2),
            },
        )
    elif verb == "summarize-codebase-architecture":
        arguments = {"project": target}
        aspects = opts.get("aspects")
        if aspects:
            arguments["aspects"] = [a for a in aspects.split(",") if a]
        result = mcp_call("get_architecture", arguments)
    elif verb == "query-codebase-graph":
        arguments = {"project": target, "query": positional[0]}
        if opts.get("max-rows"):
            arguments["max_rows"] = opts["max-rows"]
        result = mcp_call("query_graph", arguments)
    else:  # pragma: no cover — VERBS gates entry
        return 2
    return _emit_or_error(result)


DIRECTIONS = {
    "trace-codebase-calls": ("callers", "callees", "both"),
    "detect-codebase-changes": ("inbound", "outbound", "both"),
}


def _direction(value, default):
    """Map the facade's callers/callees onto the gateway's inbound/outbound."""
    mapping = {
        "callers": "inbound",
        "callees": "outbound",
        "inbound": "inbound",
        "outbound": "outbound",
        "both": "both",
    }
    return mapping.get(value or "", default)


def _usage(message):
    print("ERROR: %s" % message, file=sys.stderr)
    return 2


def _emit_or_error(result):
    if "error" in result:
        print("ERROR: %s" % result["error"], file=sys.stderr)
        if result.get("detail"):
            print(result["detail"], file=sys.stderr)
        return 1
    return _emit(result.get("text", ""))


# ── opencodebase-index: the package CLI ──────────────────────────────────────

def _warn_ignored(verb, opts, *names):
    """Name an option the selected engine cannot honour — never drop it silently."""
    for name in names:
        if opts.get(name) not in (None, ""):
            print(
                "WARN: %s ignores --%s on this engine" % (verb, name),
                file=sys.stderr,
            )


def _cbi_command():
    return shlex.split(os.environ.get("CODEBASE_INDEX_CBI", DEFAULT_CBI))


def _local_project_root(path):
    """The nearest ancestor carrying a devbot project config."""
    current = os.path.realpath(path)
    while True:
        if os.path.isfile(os.path.join(current, ".devbot.project.jsonc")):
            return current
        parent = os.path.dirname(current)
        if parent == current:
            return os.path.realpath(path)
        current = parent


def gateway_path(path):
    """The path the gateway can see for a checkout inside a container.

    `CODEBASE_MEMORY_HOST_PROJECT` is the host path of the *project root*, not
    of whatever checkout was asked for: a worktree adds its suffix below it.
    Same arithmetic as `index-project.sh`, which appends the requested path's
    relative suffix to the host root.
    """
    host = os.environ.get("CODEBASE_MEMORY_HOST_PROJECT")
    target = os.path.realpath(path)
    if not host:
        return target
    root = _local_project_root(path)
    host = host.rstrip("/")
    if target == root:
        return host
    return host + target[len(root):]


def _main_checkout(project):
    """The main checkout a linked worktree belongs to, or None."""
    try:
        out = subprocess.run(
            ["git", "-C", project, "rev-parse", "--git-common-dir"],
            capture_output=True, text=True, timeout=10,
        )
    except (OSError, subprocess.SubprocessError):
        return None
    if out.returncode != 0 or not out.stdout.strip():
        return None
    common = out.stdout.strip()
    if not os.path.isabs(common):
        common = os.path.join(project, common)
    return os.path.dirname(os.path.normpath(common))


def _ensure_engine_config(project):
    """Give a checkout its own engine config, so its index is its own.

    The embeddings engine resolves its index path from
    `<checkout>/<harness-dir>/codebase-index.json` and falls back to the main
    checkout's index when that file is absent — which is every linked worktree
    `worktree create` makes. Seeding the file is what keeps two checkouts from
    writing one index.
    """
    harness_dir = ".claude" if harness_mode(project) == "claude" else ".opencode"
    target = os.path.join(project, harness_dir, "codebase-index.json")
    if os.path.exists(target):
        return
    main = _main_checkout(project)
    if not main or os.path.realpath(main) == os.path.realpath(project):
        return
    source = os.path.join(main, harness_dir, "codebase-index.json")
    if not os.path.isfile(source):
        return
    try:
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(source, encoding="utf-8") as handle:
            content = handle.read()
        temp = target + ".tmp"
        with open(temp, "w", encoding="utf-8") as handle:
            handle.write(content)
        os.replace(temp, target)
    except OSError as exc:
        print(
            "WARN: could not seed %s (%s) — the engine may index the main checkout"
            % (target, exc),
            file=sys.stderr,
        )


def cbi_dispatch(verb, positional, opts):
    project = os.path.realpath(opts.get("project") or os.getcwd())
    _ensure_engine_config(project)
    globals_ = ["--project", project, "--host", harness_mode(project)]

    if verb == "reindex-codebase":
        argv = ["index"]
    elif verb == "search-codebase":
        argv = ["search", positional[0], "--limit", str(opts.get("limit", 20))]
    elif verb == "read-codebase-symbol":
        argv = ["definition", positional[0]]
    elif verb == "trace-codebase-calls":
        direction = opts.get("direction") or "callers"
        _warn_ignored(verb, opts, "depth")
        edges = ["callers", "callees"] if direction == "both" else [
            "callees" if direction == "callees" else "callers"
        ]
        if len(edges) == 2:
            return _cbi_two_edges(edges, positional[0], globals_)
        argv = ["graph", edges[0], positional[0]]
    elif verb == "report-codebase-status":
        argv = ["status", "--json"]
    elif verb == "detect-codebase-changes":
        # The CLI exposes a working-tree impact report, not a diff against an
        # arbitrary base — the honest scope of this verb on this engine.
        _warn_ignored(verb, opts, "depth", "direction")
        argv = ["impact", "--working-tree", "--json"]
    else:
        return _unsupported(verb, "opencodebase-index")

    command = _cbi_command() + argv + globals_
    try:
        completed = subprocess.run(
            command, capture_output=True, text=True, timeout=_CALL_TIMEOUT
        )
    except (OSError, subprocess.SubprocessError) as exc:
        print("ERROR: could not run the codebase engine: %s" % exc, file=sys.stderr)
        return 1
    if completed.returncode != 0:
        detail = (completed.stderr or completed.stdout).strip()
        print("ERROR: the codebase engine failed: %s" % detail[:2000], file=sys.stderr)
        return 1
    return _emit(completed.stdout.rstrip("\n"))


# ── Entry ────────────────────────────────────────────────────────────────────

def _cbi_two_edges(edges, symbol, globals_):
    """`--direction both` on the CLI engine: one run per edge, concatenated."""
    chunks = []
    for edge in edges:
        command = _cbi_command() + ["graph", edge, symbol] + globals_
        try:
            completed = subprocess.run(
                command, capture_output=True, text=True, timeout=_CALL_TIMEOUT
            )
        except (OSError, subprocess.SubprocessError) as exc:
            print("ERROR: could not run the codebase engine: %s" % exc, file=sys.stderr)
            return 1
        if completed.returncode != 0:
            detail = (completed.stderr or completed.stdout).strip()
            print("ERROR: the codebase engine failed: %s" % detail[:2000], file=sys.stderr)
            return 1
        chunks.append("%s:\n%s" % (edge, completed.stdout.rstrip("\n")))
    return _emit("\n\n".join(chunks))


def main(argv):
    if len(argv) < 2 or argv[1] in ("-h", "--help"):
        print(__doc__.strip())
        return 0 if len(argv) >= 2 else 2
    verb = argv[1]
    if verb not in VERBS:
        print("ERROR: unknown verb %r (see --help)" % verb, file=sys.stderr)
        return 2

    expected, allowed = VERBS[verb]
    positional, opts, i = [], {}, 2
    while i < len(argv):
        arg = argv[i]
        if arg.startswith("--"):
            name = arg[2:]
            if name not in allowed:
                print("ERROR: %s takes no --%s" % (verb, name), file=sys.stderr)
                return 2
            if i + 1 >= len(argv):
                print("ERROR: --%s needs a value" % name, file=sys.stderr)
                return 2
            opts[name] = argv[i + 1]
            i += 2
            continue
        positional.append(arg)
        i += 1
    if len(positional) != expected:
        print(
            "ERROR: %s takes %d positional argument(s)" % (verb, expected),
            file=sys.stderr,
        )
        return 2

    for name in ("limit", "depth", "max-rows"):
        if opts.get(name) not in (None, ""):
            try:
                opts[name] = int(opts[name])
            except (TypeError, ValueError):
                print("ERROR: --%s expects a number, got %r" % (name, opts[name]),
                      file=sys.stderr)
                return 2

    allowed_directions = DIRECTIONS.get(verb)
    if allowed_directions and opts.get("direction") not in (None, ""):
        if opts["direction"] not in allowed_directions:
            print(
                "ERROR: --direction must be one of %s"
                % "|".join(allowed_directions),
                file=sys.stderr,
            )
            return 2

    project_arg = opts.get("project") or ""
    if project_arg:
        # --project takes a directory OR a registered project name.
        resolve_project = _import_shared("resolve_project")
        if resolve_project is not None:
            try:
                project_arg = resolve_project.resolve_dir_arg(project_arg)
            except ValueError as exc:
                print("ERROR: --project: %s" % exc, file=sys.stderr)
                return 2
        opts["project"] = project_arg
    project = os.path.realpath(project_arg or os.getcwd())
    selected = provider(project)
    try:
        if selected == "codebase-memory":
            return cm_dispatch(verb, positional, opts)
        return cbi_dispatch(verb, positional, opts)
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode("utf-8", errors="replace")[:500]
        print("ERROR: gateway returned HTTP %s: %s" % (exc.code, detail), file=sys.stderr)
        return 1
    except (urllib.error.URLError, OSError) as exc:
        print("ERROR: gateway unreachable at %s: %s" % (_mcp_url(), exc), file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
