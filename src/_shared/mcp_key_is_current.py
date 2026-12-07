#!/usr/bin/env python3
"""Report whether a registered MCP key still matches its module template.

The staleness oracle for module-managed MCP entries, shared by every caller that
reconciles a config against the canonical manifests:

  bin/init.sh::_register_module_mcp                  (opencode, flat shape)
  src/harnesses/opencode-v2/init.sh:_register_module_mcps  (opencode-v2, nested)

Both callers REPLACE a stale entry — they hold the translated definition and
carry the entry's own enablement across the replacement, so a reinit repairs an
outdated server instead of switching it off. Claude Code is not a caller: its
init writes `.mcp.json` from the enabled manifests, so nothing there needs the
staleness answer. Touching an entry that already
matches its template is pure churn either way: a replace re-appends it at the end
of the mcp map, reordering keys and breaking reinit byte-idempotency (audit-32).

The module template is the single canonical manifest (mcp.json, {"mcp": {...}})
and is translated to the target harness shape before comparison, so config and
template always speak the same vocabulary:

  opencode   (opencode.jsonc): {"mcp":        {"<key>": {type: local, ... environment: {...}}}}
  opencode-v2(opencode.jsonc): {"mcp":        {"servers": {"<key>": {type: local, ...}}}}
  claudecode (.mcp.json):      {"mcpServers": {"<key>": {type: stdio, ... env: {...}}}}
  module     (mcp.json):       {"mcp":        {"<key>": {type: stdio|http, command, env: {...}}}}

opencode-v2 nests its servers one level deeper and inverts enablement: the
template's `enabled` reaches the config as `disabled`. Both are handled here, so
a caller passes its harness name and nothing else.

Translation runs with placeholders UNRESOLVED (mcp_translate.py --gpu/--root
omitted): the resolved values are machine-dependent (GPU string, install root,
SIGNOZ token) and legitimately differ between configs. Comparison then
normalizes the machine-dependent fields so a legitimate difference does not
trigger a re-registration — except the GPU value, which is compared exactly
when the caller supplies the expected host value (--gpu):

  - __GPU_ENABLED__     whole-value placeholder: with --gpu, the config value
                        must equal the currently-correct host value — a mismatch
                        is stale (audit-03 §4); without --gpu, any config value
                        is current (machine-dependent)
  - __DEV_BOT_ROOT__    path-prefix placeholder: the suffix after the
                        placeholder must still match (root layout drift is stale)
  - {var:NAME}          module-declared variable (root `_vars`), resolved from
                        the project config, else the global one, else its default;
                        an override stays current because the caller passes the
                        same --project/--global-config the translation used
  - {env:VAR}           env indirection (mapped per harness: opencode keeps
                        {env:VAR}, claudecode's .mcp.json carries ${VAR}) —
                        current whether the config holds the literal token in
                        either spelling, or omits the key. A header value may
                        EMBED the token ("Sentry-Bearer {env:T}") and its KEY
                        gets the same tolerance — but a config omitting the
                        whole `headers` map reads stale, since the template
                        keeps the (emptied) map
  - enabled             user-owned WHERE THE MODULE DECLARES THE FIELD: an
                        explicit value in the config is the user's switch, so it
                        is ignored by the comparison and reinit cannot undo it.
                        A config that omits the key is still stale, so a newly
                        declared default reaches existing installs. A config
                        carrying the key for a module that does NOT declare it
                        is a legacy leftover and stays stale.
  - disabled            the same field on opencode-v2, inverted: `enabled: false`
                        in the template is `disabled: true` in the config, and the
                        user-owned rule above applies to it verbatim
  - cwd                 dev-bot's own pin for a `local` server, stamped at
                        registration (opencode-v2/init.sh) or by ensure-mcp-cwd.
                        No template declares it, so a value equal to the config's
                        own directory is ignored — without that, every v2 entry
                        reads stale on the next reinit and is replaced forever. A
                        cwd pointing anywhere else is the user's and is compared.

Usage:
  mcp_key_is_current.py <config_file> <module_mcp.json> <key> <harness>
                        [--gpu VALUE] [--project DIR --global-config FILE]

Exit codes:
  0 — key absent from config, or registered def matches the template (no
      replacement needed; "absent" is trivially current — nothing to churn)
  1 — key present but STALE (differs from template) — the caller should replace
      it with the canonical definition
"""

import json
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__))))
from mcp_translate import (  # noqa: E402
    load_canonical,
    resolve_vars,
    server_map,
    translate,
)

# An env-indirection token anywhere in a string: {env:VAR} (opencode) or ${VAR}
# (claudecode). Header values may embed one; env values are whole-value-only.
ENV_REF_TOKEN = re.compile(r"\{env:[A-Za-z_][A-Za-z0-9_]*\}|\$\{[A-Za-z_][A-Za-z0-9_]*\}")


def _load_jsonc(path):
    """Read a JSONC file (comments stripped) and return parsed data."""
    with open(path) as f:
        raw = f.read()

    out = []
    i = 0
    while i < len(raw):
        if raw[i] == '"':
            j = i + 1
            while j < len(raw):
                if raw[j] == "\\":
                    j += 2
                elif raw[j] == '"':
                    j += 1
                    break
                else:
                    j += 1
            out.append(raw[i:j])
            i = j
            continue
        if raw[i : i + 2] == "//":
            j = raw.find("\n", i)
            if j == -1:
                break
            i = j
            continue
        if raw[i : i + 2] == "/*":
            j = raw.find("*/", i + 2)
            if j == -1:
                break
            i = j + 2
            continue
        out.append(raw[i])
        i += 1

    return json.loads("".join(out))


def _find_entry(data, key, harness=""):
    """Locate the entry dict for `key` in any supported map shape.

    opencode-v2 nests its servers one level deeper, under `mcp.servers`; a
    config that has not been migrated yet still holds them flat under `mcp`,
    so both spellings are read. Missing the nested one is not a detail: the key
    reads as ABSENT, which this tool reports as current, and a stale entry then
    survives every reinit.
    """
    if not isinstance(data, dict):
        return None
    if harness == "opencode-v2":
        m = data.get("mcp")
        servers = m.get("servers") if isinstance(m, dict) else None
        if isinstance(servers, dict) and isinstance(servers.get(key), dict):
            return servers[key]
    # Key at top level.
    if isinstance(data.get(key), dict):
        return data[key]
    # Key under a servers map (config files + canonical mcp.json).
    for map_key in ("mcp", "mcpServers"):
        m = data.get(map_key)
        if isinstance(m, dict) and isinstance(m.get(key), dict):
            return m[key]
    return None


def _normalize(entry, config_entry, gpu=None, harness="", config_dir=""):
    """Return a comparable copy of the translated template entry.

    Placeholders are rewritten to whatever the config resolved — the only
    runtime-dependent fields:
      - __GPU_ENABLED__    whole-value placeholder (cuda/metal/vulkan/false);
                           with `gpu` set, the config must equal it
      - __DEV_BOT_ROOT__   path-prefix placeholder (absolute install root);
                           the suffix after the placeholder must match the
                           config's value for the entry to stay current
      - {env:VAR}          env indirection: dropped from the comparison, since
                           the config holds the native token literal — opencode
                           {env:VAR}, claudecode ${VAR} (both client-resolved
                           at launch) — or omits the key
    Other differences stay visible.
    """
    entry = json.loads(json.dumps(entry))  # deep copy

    # opencode-v2 inverts enablement: the translator's `enabled` reaches the
    # config as `disabled`. Mirror that here, so the tolerance below compares
    # like with like instead of reading every v2 entry as stale.
    switch = "enabled"
    if harness == "opencode-v2" and "enabled" in entry:
        entry["disabled"] = not entry.pop("enabled")
        switch = "disabled"

    # `cwd` is dev-bot's own pin for a local server, stamped when the entry is
    # registered (opencode-v2 init) or, for an entry carried over, by
    # ensure-mcp-cwd — no template declares it. Ignore it only on the harness
    # that writes it, and only when it points at the config's own directory:
    # without this every refreshed entry reads stale on the next reinit and is
    # removed and re-appended forever. A remote entry never gets the pin
    # (ensure-mcp-cwd and the registration path both skip non-local servers), so
    # a `cwd` there is the user's and is compared like any other field.
    if (
        harness == "opencode-v2"
        and entry.get("type") == "local"
        and "cwd" not in entry
        and "cwd" in config_entry
        and config_dir
    ):
        pinned = str(config_entry.get("cwd") or "")
        if pinned and os.path.normpath(pinned) == os.path.normpath(config_dir):
            config_entry.pop("cwd", None)

    # `enabled` is user-owned, but only where the module has adopted the field:
    # once the config carries a value, the module's declared default must not
    # make the entry stale, or a routine reinit would silently undo a server the
    # user switched on. Both sides are dropped from the comparison so the value
    # itself is never a staleness signal. When the config omits the key the
    # comparison runs whole, so a release newly declaring `enabled` still lands —
    # and an `enabled` on an entry whose module declares none stays stale (the
    # pre-consolidation leftover this tool already cleans up).
    if switch in entry and switch in config_entry:
        entry.pop(switch, None)
        config_entry.pop(switch, None)

    # A header may carry an embedded {env:VAR} token — an upstream API scheme
    # prefix plus the secret on one value ("Sentry-Bearer {env:TOKEN}"). Treat it
    # like env indirection: current whether the config holds the token spelling
    # or an already-resolved value, so neither reads as staleness. This runs
    # before the env block's early return — a module may declare headers and no
    # env at all.
    headers = entry.get("headers")
    if isinstance(headers, dict):
        config_headers = config_entry.get("headers")
        config_headers = config_headers if isinstance(config_headers, dict) else {}
        for k, v in list(headers.items()):
            if isinstance(v, str) and ENV_REF_TOKEN.search(v):
                headers.pop(k)
                config_headers.pop(k, None)

    # The env block is named `environment` (opencode) or `env` (claudecode)
    # depending on the harness the template was translated for.
    env = None
    config_env = None
    for key in ("environment", "env"):
        if isinstance(entry.get(key), dict):
            env = entry[key]
            config_env = config_entry.get(key)
        elif isinstance(config_entry.get(key), dict):
            config_env = config_entry[key]
    if not isinstance(env, dict):
        return entry

    config_env = config_env if isinstance(config_env, dict) else {}
    for k, v in list(env.items()):
        if v == "__GPU_ENABLED__":
            if gpu is not None:
                # Caller supplied the currently-correct host value (the same
                # _qmd_gpu_value() init resolves the placeholder with): compare
                # the config against it, so a stale/wrong value — e.g. "false"
                # frozen from an older devbot on a GPU host — is reported stale
                # and refreshed (audit-03 §4). A matching value stays current,
                # so a correct config is never churned.
                env[k] = gpu
            else:
                resolved = config_env.get(k)
                # No expected value available: any resolved string is current
                # (GPU value is machine-dependent); a non-string (legacy
                # boolean true — audit-28) is not.
                if isinstance(resolved, str) and resolved != "__GPU_ENABLED__":
                    env[k] = resolved
        elif "__DEV_BOT_ROOT__" in v:
            prefix, _, suffix = v.partition("__DEV_BOT_ROOT__")
            cv = config_env.get(k)
            if (
                isinstance(cv, str)
                and cv
                and cv.startswith(prefix)
                and cv.endswith(suffix)
                and len(cv) >= len(prefix) + len(suffix)
            ):
                env[k] = cv
        elif v.startswith("{env:") and v.endswith("}"):
            # Env indirection (opencode spelling): current whether the config
            # resolved it, kept the literal, or omitted the key. Drop from both.
            env.pop(k)
            config_env.pop(k, None)
        elif re.fullmatch(r"\$\{[A-Za-z_][A-Za-z0-9_]*\}", v):
            # Env indirection (claudecode spelling, mapped from {env:VAR} by the
            # translator): Claude Code expands ${VAR} at launch, so the config
            # may hold the token or omit the key. Drop from both.
            env.pop(k)
            config_env.pop(k, None)
    return entry


def main():
    args = sys.argv[1:]

    gpu = None
    if "--gpu" in args:
        i = args.index("--gpu")
        if i + 1 >= len(args):
            print("--gpu requires a value", file=sys.stderr)
            sys.exit(1)
        gpu = args[i + 1]
        del args[i : i + 2]

    # A manifest may declare `_vars` its entries interpolate ({var:NAME}). The
    # values have to be resolved the same way the translation that wrote the
    # config resolved them, or an overridden URL reads as stale on every reinit
    # and the entry is replaced forever.
    project = None
    global_config = None
    for flag, dest in (("--project", "project"), ("--global-config", "global_config")):
        if flag in args:
            i = args.index(flag)
            if i + 1 >= len(args):
                print(f"{flag} requires a value", file=sys.stderr)
                sys.exit(1)
            if dest == "project":
                project = args[i + 1]
            else:
                global_config = args[i + 1]
            del args[i : i + 2]

    if len(args) != 4:
        print(
            "Usage: mcp_key_is_current.py <config_file> <module_mcp.json> <key> <harness>"
            " [--gpu VALUE] [--project DIR --global-config FILE]",
            file=sys.stderr,
        )
        sys.exit(1)

    config_file, template_file, key, harness = args

    if not os.path.isfile(config_file) or not os.path.isfile(template_file):
        # Nothing to compare — trivially current (nothing to remove).
        sys.exit(0)

    try:
        manifest = load_canonical(template_file)
        config_entry = _find_entry(_load_jsonc(config_file), key, harness)
        template_entry = _find_entry(manifest, key)
        variables = resolve_vars(manifest, project, global_config)
    except Exception as e:
        print(f"Failed to parse config/template: {e}", file=sys.stderr)
        sys.exit(0)  # fail safe: don't churn on a parse anomaly

    if config_entry is None or template_entry is None:
        # Absent from config, or no longer declared by the module — nothing to
        # refresh (and nothing for init to re-register either).
        sys.exit(0)

    try:
        translated = translate(template_entry, harness, variables=variables)
    except Exception as e:
        print(f"Failed to translate module template: {e}", file=sys.stderr)
        sys.exit(0)  # fail safe: don't churn on an invalid template

    if json.dumps(
        _normalize(
            translated, config_entry, gpu, harness, os.path.dirname(os.path.abspath(config_file))
        ),
        sort_keys=True,
    ) == \
            json.dumps(config_entry, sort_keys=True):
        sys.exit(0)  # current — skip removal
    sys.exit(1)  # stale — the caller replaces it (opencode) or removes it


if __name__ == "__main__":
    main()
