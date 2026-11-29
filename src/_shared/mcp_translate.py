#!/usr/bin/env python3
"""Translate the canonical per-module MCP manifest to a harness-shaped config.

Single source of truth for the canonical -> harness mapping that the opencode
registration path (bin/init.sh), the claudecode .mcp.json regeneration
(src/harnesses/claudecode/init.sh) and the stale-detection helper
(mcp_key_is_current.py) all consume. Keeping the mapping here, rather than
duplicated per consumer, is what prevents the drift the two-file per-harness
scheme (mcp.opencode.json / mcp.claudecode.json) suffered.

Canonical module manifest (src/agentic/<module>/mcp.json):

    { "mcp": { "<server>": { "type": "stdio"|"http",
                             "command": [argv...],   // stdio — uniform argv
                             "url": "...",           // http
                             "oauth": bool,          // http passthrough
                             "enabled": bool,        // opencode-only (see below)
                             "timeout": int,         // ms — opencode-only
                             "headers": { "K": "V" },// http-only; {env:VAR} may
                                                     // be embedded ("Bearer {env:T}")
                             "env": { "K": "V" } } } }

`enabled` (optional, defaults to true) ships a server wired but not started, so
a module can declare a heavy or optional server off by default without forcing
the user to disable the whole module. opencode honors it as
`mcp.<name>.enabled: false`. Claude Code's `.mcp.json` has no per-server on/off
— an `enabled` key in it is ignored upstream — so claudecode's caller
(`harnesses/claudecode/init.sh:_wire_mcp`) OMITS `enabled: false` servers rather
than translating them, matching opencode's not-started end state. This
translator DROPS the key either way, since it is not a Claude Code field.

`timeout` (optional, milliseconds) is the same kind of opencode-only field: it
raises the 30 s default opencode allows for connecting and fetching tools,
which a container-backed server exceeds on a cold start. Claude Code sets its
equivalent through the MCP_TIMEOUT environment variable, not `.mcp.json`, so
the translator DROPS it for claudecode.

Tokens resolved at translation time:
  {harness-dir}  -> .opencode | .claude   (wrapper/serve-script paths)
  {host}         -> opencode | claudecode (server --host args)
Placeholders __GPU_ENABLED__ and __DEV_BOT_ROOT__ are resolved only when
--gpu/--root are supplied: init passes both; mcp_key_is_current.py omits them
and applies its own placeholder-insensitive comparison afterwards.

Output shapes:
  opencode   stdio -> {type: local, command, environment}   (env renamed)
             http  -> {type: remote, url, oauth?, headers?}
             either also carries `enabled` and `timeout` when the manifest
             declares them
  claudecode stdio -> {type: stdio, command: argv[0], args: argv[1:], env}
             http  -> {type: http, url, headers?, env?}     (oauth and enabled
                                                             dropped; an embedded
                                                             {env:VAR} in a
                                                             header becomes ${VAR})

Usage:
  mcp_translate.py <manifest> <harness> [--gpu VAL] [--root PATH]

Exit codes: 0 ok (prints {"<server>": {...}, ...}); 1 invalid manifest/harness.
"""

import argparse
import json
import os
import re
import sys
from typing import Any, Optional

HARNESSES = ("opencode", "opencode-v2", "claudecode")
# 2.x shares the 1.x config shape and directory; only the plugin API differs.
HARNESS_ALIASES = {"opencode-v2": "opencode"}
TRANSPORTS = ("stdio", "http")
# Canonical entry keys the translator understands. Underscore-prefixed keys are
# annotations at any level and are ignored (hooks.json convention). Anything
# else is a migration mistake — a leftover harness-specific field such as
# "environment" — and fails loudly rather than being silently dropped.
ENTRY_KEYS = (
    "type", "command", "url", "oauth", "enabled", "timeout", "headers",
    "env", "wire_disabled",
)

# A well-formed {env:VAR} reference. An env VALUE must be exactly one of these
# (whole-value-only); a header VALUE may embed one alongside text, because an
# upstream API needs its scheme prefix on the same value
# ("Sentry-Bearer {env:SENTRY_ACCESS_TOKEN}"). Both clients expand an embedded
# token: opencode interpolates {env:VAR} natively, Claude Code substitutes
# ${VAR} anywhere in a header.
ENV_REF = re.compile(r"\{env:[A-Za-z_][A-Za-z0-9_]*\}")

HARNESS_DIRS = {"opencode": ".opencode", "claudecode": ".claude"}
# {host} resolves to the PRODUCT name each harness is known by — opencode, and
# Claude Code = "claude" (module dir is .claude, module name claudecode).
# Needed by servers whose --host arg selects their config location (e.g.
# opencodebase-index reads .opencode/codebase-index.json vs .claude/codebase-index.json).
HOST_NAMES = {"opencode": "opencode", "claudecode": "claude"}


def _substitute(
    value: Any, harness: str, gpu: Optional[str], root: Optional[str]
) -> Any:
    """Deep-replace tokens/placeholders in strings within the entry."""
    if isinstance(value, str):
        value = value.replace("{harness-dir}", HARNESS_DIRS[harness])
        value = value.replace("{host}", HOST_NAMES[harness])
        if gpu is not None:
            value = value.replace("__GPU_ENABLED__", gpu)
        if root is not None:
            value = value.replace("__DEV_BOT_ROOT__", root)
        return value
    if isinstance(value, list):
        return [_substitute(v, harness, gpu, root) for v in value]
    if isinstance(value, dict):
        return {
            k: _substitute(v, harness, gpu, root)
            for k, v in value.items()
            if not k.startswith("_")
        }
    return value


def _validate_entry(server: str, entry: Any) -> None:
    """Raise ValueError with a server-scoped message on an invalid entry."""
    if not isinstance(entry, dict):
        raise ValueError(f"server '{server}': entry must be an object")
    unknown = [k for k in entry if not k.startswith("_") and k not in ENTRY_KEYS]
    if unknown:
        raise ValueError(
            f"server '{server}': unknown key(s) {', '.join(sorted(unknown))} — "
            f"canonical keys: {', '.join(ENTRY_KEYS)}"
        )
    if "enabled" in entry and not isinstance(entry["enabled"], bool):
        raise ValueError(f"server '{server}': enabled must be a boolean")
    if "wire_disabled" in entry and not isinstance(entry["wire_disabled"], bool):
        raise ValueError(f"server '{server}': wire_disabled must be a boolean")
    if "timeout" in entry:
        timeout = entry["timeout"]
        if isinstance(timeout, bool) or not isinstance(timeout, int) or timeout <= 0:
            raise ValueError(
                f"server '{server}': timeout must be a positive integer (milliseconds)"
            )
    transport = entry.get("type")
    if transport not in TRANSPORTS:
        raise ValueError(
            f"server '{server}': unsupported transport type '{transport}' — "
            f"valid: {', '.join(TRANSPORTS)}"
        )
    if transport == "stdio":
        command = entry.get("command")
        if not isinstance(command, list) or not command or not all(
            isinstance(arg, str) for arg in command
        ):
            raise ValueError(
                f"server '{server}': stdio requires a non-empty command array"
            )
        if entry.get("url"):
            raise ValueError(f"server '{server}': stdio must not carry a url")
        if "oauth" in entry:
            raise ValueError(
                f"server '{server}': oauth is http-only — stdio servers do not use it"
            )
        if "headers" in entry:
            raise ValueError(
                f"server '{server}': headers is http-only — stdio servers do not use it"
            )
    else:  # http
        if not isinstance(entry.get("url"), str) or not entry["url"]:
            raise ValueError(f"server '{server}': http requires a url")
        if entry.get("command"):
            raise ValueError(
                f"server '{server}': http must not carry a command (use url)"
            )
    env = entry.get("env")
    if env is not None and (
        not isinstance(env, dict)
        or not all(isinstance(k, str) and isinstance(v, str) for k, v in env.items())
    ):
        raise ValueError(f"server '{server}': env must map string keys to string values")
    if isinstance(env, dict):
        for key, value in env.items():
            if isinstance(value, str) and "{env:" in value:
                # Env indirection is whole-value-only: {env:VAR} must be the
                # entire value (opencode and Claude Code both expand it
                # natively at launch). An embedded or malformed token would
                # expand on one harness and stay literal on the other — reject.
                if not ENV_REF.fullmatch(value):
                    raise ValueError(
                        f"server '{server}': env key '{key}' value '{value}' — "
                        f"{{env:VAR}} must be a well-formed whole value"
                    )
            # Same rule as a header: ${VAR} is not the canonical spelling, so
            # opencode would keep it literal while Claude Code expanded it.
            if isinstance(value, str) and re.search(
                r"\$\{[A-Za-z_][A-Za-z0-9_]*\}", value
            ):
                raise ValueError(
                    f"server '{server}': env key '{key}' uses ${{VAR}} — the "
                    f"canonical manifest spells env indirection {{env:VAR}}"
                )
    headers = entry.get("headers")
    # Presence, not non-null, is the contract: both emitters key off presence, so
    # a `null` would otherwise reach the harness config as `headers: null`.
    if "headers" in entry and (
        not isinstance(headers, dict)
        or not all(
            isinstance(k, str) and isinstance(v, str) for k, v in headers.items()
        )
    ):
        raise ValueError(
            f"server '{server}': headers must map string keys to string values"
        )
    if isinstance(headers, dict):
        for key, value in headers.items():
            # Embedded is allowed here, malformed is not: strip every well-formed
            # token and reject if a fragment survives.
            if "{env:" in ENV_REF.sub("", value):
                raise ValueError(
                    f"server '{server}': header '{key}' carries a malformed "
                    f"{{env:VAR}} token — must be a well-formed {{env:NAME}}"
                )
            # The canonical manifest spells env indirection {env:VAR}; a ${VAR}
            # here would stay literal on opencode while Claude Code expanded it.
            if re.search(r"\$\{[A-Za-z_][A-Za-z0-9_]*\}", value):
                raise ValueError(
                    f"server '{server}': header '{key}' uses ${{VAR}} — the "
                    f"canonical manifest spells env indirection {{env:VAR}}"
                )


def load_canonical(path: str) -> Any:
    """Return the parsed canonical manifest (raises on parse error)."""
    with open(path) as f:
        return json.load(f)


def server_map(data: Any) -> dict[str, Any]:
    """Return {server: entry} for the manifest, dropping underscore keys."""
    if not isinstance(data, dict):
        raise ValueError("manifest must be a JSON object")
    mcp = data.get("mcp")
    if not isinstance(mcp, dict):
        raise ValueError("manifest must carry an 'mcp' object")
    return {k: v for k, v in mcp.items() if not k.startswith("_")}


def _map_env_value(value: Any, harness: str) -> Any:
    """Translate one env value to the target harness's native syntax.

    {env:VAR} indirection (whole-value-only, validated in _validate_entry) is
    native to both clients but spelled differently: opencode expands {env:VAR}
    in its config; Claude Code expands ${VAR} in .mcp.json. Mapping here — the
    single translation site — keeps secrets out of the claudecode config file
    (never resolved to plaintext at registration).
    """
    if (
        harness == "claudecode"
        and isinstance(value, str)
        and re.fullmatch(r"\{env:[A-Za-z_][A-Za-z0-9_]*\}", value)
    ):
        return "${" + value[5:-1] + "}"
    return value


def _map_env_refs(value: str) -> str:
    """Rewrite every embedded {env:VAR} to Claude Code's native ${VAR}."""
    return ENV_REF.sub(lambda m: "${" + m.group(0)[len("{env:") : -1] + "}", value)


def translate(
    entry: Any,
    harness: str,
    gpu: Optional[str] = None,
    root: Optional[str] = None,
) -> dict[str, Any]:
    """Return the harness-shaped deep copy of one canonical entry."""
    if harness not in HARNESSES:
        raise ValueError(
            f"unsupported harness '{harness}' — valid: {', '.join(HARNESSES)}"
        )
    # 2.x accepts the 1.x shapes, so translate onto the opencode branch — but
    # keep the caller's name for the tokens, which resolve to .opencode either way.
    shape_harness = HARNESS_ALIASES.get(harness, harness)
    _validate_entry("<server>", entry)
    # Tokens ({harness-dir}, {host}) resolve to the same place, so use the shape
    # name from here on.
    harness = shape_harness

    transport = entry["type"]

    if shape_harness == "opencode":
        if transport == "stdio":
            out: dict[str, Any] = {
                "type": "local",
                "command": _substitute(entry["command"], harness, gpu, root),
            }
        else:
            out = {
                "type": "remote",
                "url": _substitute(entry["url"], harness, gpu, root),
            }
            if "oauth" in entry:
                out["oauth"] = entry["oauth"]
            if "headers" in entry:
                out["headers"] = _substitute(entry["headers"], harness, gpu, root)
        # wire_disabled asks for "registered but not started", which opencode
        # spells `enabled: false`.
        if entry.get("wire_disabled"):
            out["enabled"] = False
        elif "enabled" in entry:
            out["enabled"] = entry["enabled"]
        if "timeout" in entry:
            out["timeout"] = entry["timeout"]
        env = entry.get("env")
        if isinstance(env, dict) and env:
            out["environment"] = {
                k: _map_env_value(v, harness)
                for k, v in _substitute(env, harness, gpu, root).items()
            }
        return out

    # claudecode. `enabled` is dropped: .mcp.json has no per-server on/off — an
    # `enabled` key in it is ignored upstream. The caller skips `enabled: false`
    # servers before reaching here, so the dropped key only appears on servers
    # that are being wired enabled anyway. `timeout` is dropped too: Claude Code
    # takes its equivalent from MCP_TIMEOUT, not from .mcp.json.
    if transport == "stdio":
        argv = _substitute(entry["command"], harness, gpu, root)
        out = {"type": "stdio", "command": argv[0]}
        if len(argv) > 1:
            out["args"] = argv[1:]
    else:
        out = {"type": "http", "url": _substitute(entry["url"], harness, gpu, root)}
        if "headers" in entry:
            out["headers"] = {
                k: _map_env_refs(v)
                for k, v in _substitute(entry["headers"], harness, gpu, root).items()
            }
    env = entry.get("env")
    if isinstance(env, dict) and env:
        out["env"] = {
            k: _map_env_value(v, harness)
            for k, v in _substitute(env, harness, gpu, root).items()
        }
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Translate a canonical mcp.json manifest to a harness shape."
    )
    parser.add_argument(
        "paths",
        nargs="+",
        help="<manifest> <harness> — with --batch, one or more manifests and "
        "--harness instead of a trailing positional",
    )
    parser.add_argument(
        "--harness", choices=HARNESSES, help="target harness (single mode may also pass it last)"
    )
    parser.add_argument("--gpu", help="resolve __GPU_ENABLED__ to this value")
    parser.add_argument("--root", help="resolve __DEV_BOT_ROOT__ to this path")
    parser.add_argument(
        "--batch",
        action="store_true",
        help="translate every given manifest, one JSON line per manifest "
        '({"module": <dir name>, "servers": {...}} or {"module": ..., "error": ...}). '
        "An init wires every enabled module's manifest and a process per module "
        "dominated its runtime.",
    )
    args = parser.parse_args(argv)

    def translate_manifest(path, harness):
        servers = server_map(load_canonical(path))
        translated = {}
        for name, entry in servers.items():
            _validate_entry(name, entry)
            translated[name] = translate(entry, harness, args.gpu, args.root)
        return translated

    if args.batch:
        if not args.harness:
            parser.error("--batch needs --harness")
        for path in args.paths:
            module = os.path.basename(os.path.dirname(os.path.abspath(path)))
            try:
                record = {"module": module, "servers": translate_manifest(path, args.harness)}
            except Exception as e:
                # Any failure belongs to this manifest alone: the contract is one
                # record per manifest, so a shape this translator did not expect
                # must not discard the records for the ones after it.
                record = {"module": module, "error": str(e)}
            print(json.dumps(record))
        return 0

    # Single mode keeps the documented shape: <manifest> <harness>.
    manifest = args.paths[0]
    harness = args.paths[1] if len(args.paths) > 1 else args.harness
    if len(args.paths) > 2 or harness not in HARNESSES:
        parser.error("usage: mcp_translate.py <manifest> <harness> [--gpu G] [--root R]")

    try:
        translated = translate_manifest(manifest, harness)
    except (OSError, ValueError, json.JSONDecodeError) as e:
        print(f"FATAL: mcp_translate: {e}", file=sys.stderr)
        return 1

    print(json.dumps(translated, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
