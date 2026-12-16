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

`enabled_when_untoggled` (optional array of harness names) is for a server that
is off by default on harnesses with a per-server toggle but should be wired
enabled on one without a toggle: `enabled: false` plus
`enabled_when_untoggled: ["claudecode"]` keeps opencode's default off while
Claude Code wires it whenever the module is enabled. `enabled_for(entry,
harness)` is the one predicate callers use to honour it.

`timeout` (optional, milliseconds) is the same kind of opencode-only field: it
raises the 30 s default opencode allows for connecting and fetching tools,
which a container-backed server exceeds on a cold start. Claude Code sets its
equivalent through the MCP_TIMEOUT environment variable, not `.mcp.json`, so
the translator DROPS it for claudecode.

Tokens resolved at translation time:
  {harness-dir}  -> .opencode | .claude   (wrapper/serve-script paths)
  {host}         -> opencode | claudecode (server --host args)
  {var:NAME}     -> the effective value of the module-declared variable NAME
                    (see "Module-declared variables" below)
Placeholders __GPU_ENABLED__ and __DEV_BOT_ROOT__ are resolved only when
--gpu/--root are supplied: init passes both; mcp_key_is_current.py omits them
and applies its own placeholder-insensitive comparison afterwards.

Module-declared variables (`_vars`)
-----------------------------------
A manifest may declare, at its ROOT (a sibling of `mcp`), the variables its
servers interpolate with `{var:NAME}`:

    { "_vars": { "SIGNOZ_MCP_URL": { "section": "signoz", "config": "mcp_url",
                                     "default": "https://example.com/mcp" } },
      "mcp": { "signoz": { "type": "http", "url": "{var:SIGNOZ_MCP_URL}" } } }

`section` is optional and names a block of the config (`signoz.mcp_url`); without
it the key is top-level. `default` is optional too, and a manifest should use it
only for a value that belongs to the code: a deployment endpoint belongs to the
user's config, where the migration and the shipped dist config can seed it and a
project can override it.
`resolve_vars` reads the key with project -> global precedence
(resolve_project.resolve_setting), falling back to `default`. Resolution needs
the project root and the global config path, so every caller that registers a
server — or compares one against its template — passes --project/--global-config,
the same two values on both sides. Without them only `default` applies, which
would make an overridden entry read as stale on every reinit.

An unresolved `{var:NAME}` (no config value, no default) or one the manifest
never declared is a ValueError, never a literal shipped into a config.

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
    "type", "command", "url", "oauth", "enabled", "enabled_when_untoggled",
    "timeout", "headers", "env", "wire_disabled",
)

# A well-formed {env:VAR} reference. An env VALUE must be exactly one of these
# (whole-value-only); a header VALUE may embed one alongside text, because an
# upstream API needs its scheme prefix on the same value
# ("Sentry-Bearer {env:SENTRY_ACCESS_TOKEN}"). Both clients expand an embedded
# token: opencode interpolates {env:VAR} natively, Claude Code substitutes
# ${VAR} anywhere in a header.
ENV_REF = re.compile(r"\{env:[A-Za-z_][A-Za-z0-9_]*\}")
# A module-declared variable, filled from the manifest's root `_vars`.
VAR_REF = re.compile(r"\{var:([A-Za-z_][A-Za-z0-9_]*)\}")


class UnsetVar(ValueError):
    """A declared {var:NAME} that neither the config nor a default supplies.

    Distinct from a malformed manifest on purpose: a module whose endpoint lives
    in the user's config is merely unconfigured, so a batch can skip it and say
    so instead of failing the run it shares with every other module.
    """

HARNESS_DIRS = {"opencode": ".opencode", "claudecode": ".claude"}
# {host} resolves to the PRODUCT name each harness is known by — opencode, and
# Claude Code = "claude" (module dir is .claude, module name claudecode).
# Needed by servers whose --host arg selects their config location (e.g.
# opencodebase-index reads .opencode/codebase-index.json vs .claude/codebase-index.json).
HOST_NAMES = {"opencode": "opencode", "claudecode": "claude"}


def _substitute(
    value: Any,
    harness: str,
    gpu: Optional[str],
    root: Optional[str],
    variables: Optional[dict[str, str]] = None,
) -> Any:
    """Deep-replace tokens/placeholders in strings within the entry."""
    if isinstance(value, str):
        value = value.replace("{harness-dir}", HARNESS_DIRS[harness])
        value = value.replace("{host}", HOST_NAMES[harness])
        # Always run the var pass, even with nothing resolved: a {var:NAME} the
        # manifest never declared has to fail here rather than reach a config as
        # a literal the client would dial.
        value = _fill_vars(value, variables or {})
        if gpu is not None:
            value = value.replace("__GPU_ENABLED__", gpu)
        if root is not None:
            value = value.replace("__DEV_BOT_ROOT__", root)
        return value
    if isinstance(value, list):
        return [_substitute(v, harness, gpu, root, variables) for v in value]
    if isinstance(value, dict):
        return {
            k: _substitute(v, harness, gpu, root, variables)
            for k, v in value.items()
            if not k.startswith("_")
        }
    return value


def _fill_vars(text: str, variables: dict[str, str]) -> str:
    """Replace every {var:NAME} with its resolved value, raising when undeclared.

    A name the manifest never declared is a mistake in the manifest, and a
    literal left in a harness config is the failure mode worth avoiding: the
    client would then dial a URL spelled `{var:...}`.
    """

    def _one(match: "re.Match[str]") -> str:
        name = match.group(1)
        if name not in variables:
            raise ValueError(
                f"unresolved {{var:{name}}} — declare it in the manifest's _vars"
            )
        return variables[name]

    return VAR_REF.sub(_one, text)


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
    if "enabled_when_untoggled" in entry:
        untoggled = entry["enabled_when_untoggled"]
        if not isinstance(untoggled, list) or not all(
            isinstance(name, str) and name in HARNESSES for name in untoggled
        ):
            raise ValueError(
                f"server '{server}': enabled_when_untoggled must be a list of "
                f"harness names ({', '.join(HARNESSES)})"
            )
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


def resolve_vars(
    data: Any,
    project_root: Optional[str] = None,
    global_config: Optional[str] = None,
) -> dict[str, str]:
    """Return {NAME: value} for a manifest's root `_vars` declarations.

    Each declaration is {"config": <key>, "default": <value>}, or a bare string
    read as the default. The config key is read with project -> global
    precedence; `default` answers when the key is unset — and when the caller
    passed no project root and global config to read, which is how the staleness
    oracle resolves a template it has nothing to read the override from.
    """
    declared = data.get("_vars") if isinstance(data, dict) else None
    if declared is None:
        return {}
    if not isinstance(declared, dict):
        raise ValueError("manifest '_vars' must be an object")

    resolved: dict[str, str] = {}
    for name, spec in declared.items():
        if isinstance(spec, str):
            spec = {"default": spec}
        if not isinstance(spec, dict):
            raise ValueError(
                f"_vars '{name}': must be an object with config/default, or a string"
            )
        unknown = [k for k in spec if k not in ("section", "config", "default")]
        if unknown:
            raise ValueError(
                f"_vars '{name}': unknown key(s) {', '.join(sorted(unknown))} — "
                f"canonical keys: section, config, default"
            )

        raw = None
        config_key = spec.get("config")
        section = spec.get("section", "")
        qualified = f"{section}.{config_key}" if section and config_key else (config_key or "")
        if not isinstance(section, str):
            raise ValueError(f"_vars '{name}': section must be a string")
        # Validated whether or not a default exists: a `config: false` typo must
        # not hide behind the default and leave the override unreachable.
        if "config" in spec and (not isinstance(config_key, str) or not config_key):
            raise ValueError(f"_vars '{name}': config must be a non-empty string")
        if isinstance(config_key, str) and config_key and project_root and global_config:
            # Imported lazily: only a manifest that declares variables pays for
            # the reader, which lives beside this file.
            from resolve_project import resolve_setting

            raw = resolve_setting(global_config, project_root, config_key, section=section)
            # Only None/"" mean "unset". A `false`, `0` or a list is an
            # override that has to be rejected, not truthiness-tested away into
            # the default — that is the difference between a loud mistake and a
            # URL nobody can explain.
            if raw is not None and not isinstance(raw, str):
                raise ValueError(
                    f"_vars '{name}': config key '{qualified}' must hold a string"
                )
            # `""` and a whitespace-only value both mean "no value" here: the
            # former is what resolve_setting treats as unset, and the latter
            # would otherwise resolve to an endpoint no client can dial.
            if isinstance(raw, str) and not raw.strip():
                raw = None
        value = raw or ""
        if not value and "default" in spec:
            # A declared default is validated, not truthiness-tested: `false`,
            # `0` or `[]` is a broken manifest and must be an error, never the
            # "unconfigured" skip a genuine config gap produces.
            default = spec["default"]
            if not isinstance(default, str) or not default.strip():
                raise ValueError(f"_vars '{name}': default must be a non-blank string")
            value = default
        if not value:
            raise UnsetVar(
                f"_vars '{name}': neither a config value"
                + (f" for '{qualified}'" if config_key else "")
                + " nor a default is set"
            )
        resolved[name] = value
    return resolved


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


def enabled_for(entry: Any, harness: str) -> bool:
    """Whether `harness` wires this server enabled (see module docstring)."""
    if not isinstance(entry, dict):
        return False
    if entry.get("enabled", True) is not False:
        return True
    names = entry.get("enabled_when_untoggled") or []
    shape = HARNESS_ALIASES.get(harness, harness)
    return harness in names or shape in names


def translate(
    entry: Any,
    harness: str,
    gpu: Optional[str] = None,
    root: Optional[str] = None,
    variables: Optional[dict[str, str]] = None,
) -> dict[str, Any]:
    """Return the harness-shaped deep copy of one canonical entry."""
    if harness not in HARNESSES:
        raise ValueError(
            f"unsupported harness '{harness}' — valid: {', '.join(HARNESSES)}"
        )
    wired_enabled = enabled_for(entry, harness)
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
                "command": _substitute(entry["command"], harness, gpu, root, variables),
            }
        else:
            out = {
                "type": "remote",
                "url": _substitute(entry["url"], harness, gpu, root, variables),
            }
            if "oauth" in entry:
                out["oauth"] = entry["oauth"]
            if "headers" in entry:
                out["headers"] = _substitute(entry["headers"], harness, gpu, root, variables)
        # wire_disabled asks for "registered but not started", which opencode
        # spells `enabled: false`.
        if entry.get("wire_disabled"):
            out["enabled"] = False
        elif "enabled" in entry:
            out["enabled"] = wired_enabled
        if "timeout" in entry:
            out["timeout"] = entry["timeout"]
        env = entry.get("env")
        if isinstance(env, dict) and env:
            out["environment"] = {
                k: _map_env_value(v, harness)
                for k, v in _substitute(env, harness, gpu, root, variables).items()
            }
        return out

    # claudecode. `enabled` is dropped: .mcp.json has no per-server on/off — an
    # `enabled` key in it is ignored upstream. The caller skips `enabled: false`
    # servers before reaching here, so the dropped key only appears on servers
    # that are being wired enabled anyway. `timeout` is dropped too: Claude Code
    # takes its equivalent from MCP_TIMEOUT, not from .mcp.json.
    if transport == "stdio":
        argv = _substitute(entry["command"], harness, gpu, root, variables)
        out = {"type": "stdio", "command": argv[0]}
        if len(argv) > 1:
            out["args"] = argv[1:]
    else:
        out = {"type": "http", "url": _substitute(entry["url"], harness, gpu, root, variables)}
        if "headers" in entry:
            out["headers"] = {
                k: _map_env_refs(v)
                for k, v in _substitute(entry["headers"], harness, gpu, root, variables).items()
            }
    env = entry.get("env")
    if isinstance(env, dict) and env:
        out["env"] = {
            k: _map_env_value(v, harness)
            for k, v in _substitute(env, harness, gpu, root, variables).items()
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
        "--project",
        help="project root whose .devbot.project.jsonc overrides a manifest's "
        "_vars; without it only the declared defaults apply",
    )
    parser.add_argument(
        "--global-config",
        dest="global_config",
        help="global config file, the fallback for a manifest's _vars "
        "(used with --project)",
    )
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
        data = load_canonical(path)
        servers = server_map(data)
        variables = resolve_vars(data, args.project, args.global_config)
        translated = {}
        for name, entry in servers.items():
            _validate_entry(name, entry)
            translated[name] = translate(
                entry, harness, args.gpu, args.root, variables
            )
        return translated

    if args.batch:
        if not args.harness:
            parser.error("--batch needs --harness")
        for path in args.paths:
            module = os.path.basename(os.path.dirname(os.path.abspath(path)))
            try:
                record = {"module": module, "servers": translate_manifest(path, args.harness)}
            except UnsetVar as e:
                # Configuration gap, not a defect: the caller warns and skips it.
                record = {"module": module, "skipped": str(e)}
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
        parser.error(
            "usage: mcp_translate.py <manifest> <harness> "
            "[--gpu G] [--root R] [--project P --global-config C]"
        )

    try:
        translated = translate_manifest(manifest, harness)
    except (OSError, ValueError, json.JSONDecodeError) as e:
        print(f"FATAL: mcp_translate: {e}", file=sys.stderr)
        return 1

    print(json.dumps(translated, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
