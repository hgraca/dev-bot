#!/usr/bin/env python3
"""Resolve the module gate: which modules are disabled for a project.

Two callers need this answer and must never disagree:

  * a project's own wiring (`_devbot_get_disabled_modules`), which decides what
    init/install provisions and which module scripts run;
  * the shared container stack (`_devbot_get_shared_disabled_modules`), which is
    install-level — one compose project serves every harness and every project —
    so `devbot up` must select a module when ANY registered project enables it.

Usage:
  module_gate.py --shared <dir> --config <global.jsonc> [--mem-provider <p>]
                 [--project <dir>] [--union]

Prints the disabled set as a JSON array, sorted. `--union` intersects the
per-project sets over every `--project` and every project registered in the
global config, so a module stays disabled only when all of them disable it.
"""

import json
import os
import sys


def parse_args(argv):
    opts = {"shared": None, "config": None, "mem": "", "projects": [], "union": False}
    i = 0
    while i < len(argv):
        arg = argv[i]
        if arg == "--union":
            opts["union"] = True
        elif arg in ("--shared", "--config", "--mem-provider", "--project"):
            i += 1
            if i >= len(argv):
                raise SystemExit(2)
            key = {"--shared": "shared", "--config": "config",
                   "--mem-provider": "mem", "--project": "projects"}[arg]
            if key == "projects":
                opts["projects"].append(argv[i])
            else:
                opts[key] = argv[i]
        else:
            raise SystemExit(2)
        i += 1
    if not opts["shared"] or not opts["config"]:
        raise SystemExit(2)
    return opts


def load(loader, path):
    if not path:
        return {}
    try:
        data = loader(path)
    except OSError:
        return {}
    except Exception:
        return {}
    return data if isinstance(data, dict) else {}


def harness_names(shared_dir):
    names = {"opencode", "opencode-v2", "claudecode"}
    # Beside this library, not under DEV_BOT_ROOT — tests override that to a sandbox.
    harnesses_dir = os.path.join(shared_dir, "..", "harnesses")
    if os.path.isdir(harnesses_dir):
        names |= {
            n for n in os.listdir(harnesses_dir)
            if os.path.isdir(os.path.join(harnesses_dir, n))
        }
    return names


def map_disabled(global_states, project_states, harnesses):
    """The `modules` maps' contribution: a project may enable what the global
    config disables, and may disable what it enables."""
    disabled = set()
    for m, v in global_states.items():
        if m in harnesses:
            continue
        if project_states.get(m, v) is False:
            disabled.add(m)
    for m, v in project_states.items():
        if m in harnesses:
            continue
        if m not in global_states and v is False:
            disabled.add(m)
    return disabled


def main(argv):
    opts = parse_args(argv)
    sys.path.insert(0, opts["shared"])
    try:
        from read_jsonc import load_jsonc
        import resolve_project
    except Exception:  # pragma: no cover - a broken install still wires something
        print("[]")
        return 0

    global_cfg = load(load_jsonc, opts["config"])
    harnesses = harness_names(opts["shared"])

    projects = list(opts["projects"])
    if opts["union"]:
        registered = global_cfg.get("projects")
        if isinstance(registered, list):
            projects += [
                p for p in registered
                if isinstance(p, str) and os.path.isabs(p) and os.path.isdir(p)
            ]

    # The module maps and harness come from the shared resolver: a polyrepo
    # session's child reads the polyrepo's governing config, while the
    # machine-wide union keeps each registered project on its own config.
    def selections_for(project_dir):
        session = project_dir if opts["union"] and project_dir else ""
        modules = resolve_project.resolve_setting(
            opts["config"], project_dir, "modules", {}, session_root=session
        )
        harness = resolve_project.resolve_setting(
            opts["config"],
            project_dir or os.getcwd(),
            "harness",
            None,
            session_root=session,
        )
        if harness in ({}, []):
            harness = resolve_project.resolve_setting(
                opts["config"], "", "harness", None
            )
        return modules if isinstance(modules, dict) else {}, harness

    selections = [selections_for(project_dir) for project_dir in projects]
    if not selections:
        selections.append(selections_for(""))

    sets = []
    chosen = []
    for project_states, selected in selections:
        sets.append(map_disabled({}, project_states, harnesses))
        chosen.append(selected if selected in harnesses else "opencode")

    if opts["union"]:
        disabled = set.intersection(*sets)
        selected_harnesses = set(chosen)
    else:
        disabled = set(sets[0])
        selected_harnesses = {chosen[0]}

    provider = global_cfg.get("codebase_index_provider")
    # The pre-1.26 spelling of the Ollama engine, until the 1.26.0 migration lands.
    if provider == "codebase-index":
        provider = "opencodebase-index"
    disabled.add("codebase-memory" if provider == "opencodebase-index" else "opencodebase-index")

    mem_provider = opts["mem"] or global_cfg.get("memory_search_provider")
    if mem_provider not in ("qmd", "mdctx", "md-search"):
        mem_provider = "md-search"
    for engine in ("qmd", "mdctx", "md-search"):
        if engine != mem_provider:
            disabled.add(engine)

    disabled |= harnesses - selected_harnesses
    print(json.dumps(sorted(disabled)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
