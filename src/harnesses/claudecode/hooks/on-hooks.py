#!/usr/bin/env python3
# =============================================================================
# src/harnesses/claudecode/hooks/on-hooks.py
# Generic claudecode hook dispatcher — reads every module's hooks.json manifest
# and routes claudecode hook input to the declared commands.
#
# Usage (invoked from .claude/settings.local.json):
#   python3 src/harnesses/claudecode/hooks/on-hooks.py <phase>
#
# Phases:
#   pre-tool   → PreToolUse (Bash)          → command.before
#   post-file  → PostToolUse (Edit|Write)   → file.edited
#   post-bash  → PostToolUse (Bash)         → command.after
#   stop       → Stop                       → session.idle
#   startup    → SessionStart               → session.created
#
# Session start publishes the session id and the primary agent to
# $CLAUDE_ENV_FILE (available only to session-lifecycle hooks); the pre-tool
# phase injects each caller's own agent name into its Bash command — see
# write_session_env() and inject_agent_env().
# =============================================================================

import datetime
import json
import os
import re
import shlex
import subprocess
import sys

DEV_BOT_ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.realpath(__file__)), "..", "..", "..", ".."))

# Claude Code exports no session-id environment variable to the shell (upstream
# issue 47018), so a per-session artefact (grade-tools) cannot name its own
# session from Bash. A hook may instead write shell assignments to
# $CLAUDE_ENV_FILE, which Claude Code runs as a preamble before every Bash
# command — the claudecode equivalent of opencode's shell.env hook.
ENV_FILE_VAR = "CLAUDE_ENV_FILE"
SESSION_ID_ENV = "DEV_BOT_SESSION_ID"
AGENT_NAME_ENV = "DEV_BOT_AGENT_NAME"
SESSION_USAGE_TOOL = "mcp__devbot-tools__session-usage"
# Last-resort name when neither the payload nor .claude/settings.json declares
# one (init.sh writes "devbot" as the default agent).
PRIMARY_AGENT_NAME = "devbot"


def resolve_primary_agent():
    """The session's primary agent, from .claude/settings.json `agent`.

    Claude Code exports CLAUDE_PROJECT_DIR to the hook process, and init.sh
    writes the default agent there. Hard-coding the name would mislabel any
    session whose agent is not devbot (a teamlead-primary install, an --agent
    run).
    """
    project_dir = (os.environ.get("CLAUDE_PROJECT_DIR") or "").strip()
    if project_dir:
        try:
            with open(
                os.path.join(project_dir, ".claude", "settings.json"),
                encoding="utf-8",
            ) as fh:
                name = (json.load(fh).get("agent") or "").strip()
            if name:
                return name
        except Exception:
            pass
    return PRIMARY_AGENT_NAME


def is_plain_relative(value):
    """A config path that cannot escape the project (see functions.sh)."""
    if os.path.isabs(value) or value.startswith("~"):
        return False
    return ".." not in value.replace("\\", "/").split("/")


def devbot_dir(project_dir):
    """The project's agent home, resolved exactly as the tool resolves it."""
    try:
        sys.path.insert(0, os.path.join(DEV_BOT_ROOT, "src", "_shared"))
        from read_jsonc import load_jsonc

        value = load_jsonc(os.path.join(project_dir, ".devbot.project.jsonc")).get(
            "devbot_dir"
        )
        if isinstance(value, str) and is_plain_relative(value):
            return value
    except Exception:
        pass
    return ".agents"


def write_session_marker(data):
    """Record the session id where a tool call can read it.

    Best-effort fallback only: `session-arg` binds the id per call. The MCP
    server process never receives the Bash preamble, so a file is the one
    channel left when the injection hook is disabled.
    """
    session_id = (data.get("session_id") or "").strip()
    project_dir = (os.environ.get("CLAUDE_PROJECT_DIR") or "").strip()
    if not session_id or not project_dir:
        return
    try:
        logs = os.path.join(project_dir, devbot_dir(project_dir), "logs")
        os.makedirs(logs, exist_ok=True)
        with open(os.path.join(logs, "session-claudecode"), "w", encoding="utf-8") as fh:
            fh.write(session_id + "\n")
    except OSError:
        pass


def write_session_env(data):
    """Publish the session id and the running agent to the Bash preamble.

    Best-effort: CLAUDE_ENV_FILE is documented as available only to session-
    lifecycle hooks (SessionStart/Setup/CwdChanged/FileChanged), so on other
    phases the variable is absent and the write is a no-op. The authoritative
    per-caller name for tool calls is injected by inject_agent_env(). The file
    is rewritten whole, never appended, so it stays a fixed two lines.
    """
    path = (os.environ.get(ENV_FILE_VAR) or "").strip()
    session_id = (data.get("session_id") or "").strip()
    if not path or not session_id:
        return
    agent = (data.get("agent_type") or "").strip() or resolve_primary_agent()
    preamble = "".join(
        [
            "export %s=%s\n" % (SESSION_ID_ENV, shlex.quote(session_id)),
            "export %s=%s\n" % (AGENT_NAME_ENV, shlex.quote(agent)),
        ]
    )
    try:
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(preamble)
    except OSError:
        # A missing or unwritable preamble file must not break the phase the
        # harness is actually running — the identity is best-effort.
        pass


def inject_agent_env(data, command):
    """Return PreToolUse JSON exporting the caller's agent for a Bash call.

    A subagent's tool-event payload carries agent_type, but the shared preamble
    file holds one name and is not available to PreToolUse hooks, so the name
    would otherwise stay at the primary's. updatedInput replaces the tool input
    before it runs, giving the caller's own shell the right value regardless of
    concurrent callers. Returns None when there is nothing to inject (no
    agent_type, a non-Bash tool, or a malformed payload).
    """
    agent = (data.get("agent_type") or "").strip()
    if not agent or not command:
        return None
    if (data.get("tool_name") or "").lower() not in ("bash", "shell"):
        return None
    tool_input = data.get("tool_input")
    if not isinstance(tool_input, dict):
        return None
    updated = dict(tool_input)
    updated["command"] = "export %s=%s; %s" % (
        AGENT_NAME_ENV,
        shlex.quote(agent),
        command,
    )
    return json.dumps(
        {
            "hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "updatedInput": updated,
            },
        }
    )


def inject_session_arg(data):
    """Return PreToolUse JSON naming the calling session for session-usage.

    Claude Code runs one process per session, but the MCP server is long-lived
    and shared, so the tool cannot infer its caller. updatedInput binds the id
    per call — the marker file is only a fallback for a disabled hook.
    """
    if (data.get("tool_name") or "").lower() != SESSION_USAGE_TOOL:
        return None
    session_id = (data.get("session_id") or "").strip()
    tool_input = data.get("tool_input")
    if not session_id or not isinstance(tool_input, dict):
        return None
    raw = tool_input.get("args")
    args = [str(arg) for arg in raw] if isinstance(raw, list) else []
    # The hook is the identity boundary: a caller-supplied --session is replaced
    # by the real one, never trusted.
    kept = []
    skip_next = False
    for arg in args:
        if skip_next:
            skip_next = False
            continue
        if arg == "--session":
            skip_next = True
            continue
        if arg.startswith("--session="):
            continue
        kept.append(arg)
    updated = dict(tool_input)
    updated["args"] = [*kept, "--session", session_id]
    return json.dumps(
        {
            "hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "updatedInput": updated,
            },
        }
    )


# ── Disabled modules ─────────────────────────────────────────────────────────
def _config(path):
    """A JSONC config document, or an empty one when it is absent or broken."""
    try:
        shared = os.path.join(DEV_BOT_ROOT, "src", "_shared")
        if shared not in sys.path:
            sys.path.insert(0, shared)
        from read_jsonc import load_jsonc
        data = load_jsonc(path)
    except Exception:
        return {}
    return data if isinstance(data, dict) else {}


def disabled_modules(project_dir):
    """Modules switched off for this project.

    Mirrors src/_shared/functions.sh::_devbot_get_disabled_modules: the project
    map overrides the global one, a module absent from both is enabled, the
    harness directories are selected by the root `harness` key, and the two
    engine pairs contribute whichever one is not selected.
    """
    global_path = os.environ.get("DEV_BOT_GLOBAL_CONFIG") or os.path.join(
        DEV_BOT_ROOT, ".devbot.global.jsonc"
    )
    global_cfg = _config(global_path)
    project_cfg = _config(os.path.join(project_dir, ".devbot.project.jsonc")) if project_dir else {}

    def setting(key):
        value = project_cfg.get(key)
        if value in (None, "", {}, []):
            value = global_cfg.get(key)
        return value

    harnesses_dir = os.path.join(DEV_BOT_ROOT, "src", "harnesses")
    harnesses = {"opencode", "opencode-v2", "claudecode"}
    if os.path.isdir(harnesses_dir):
        harnesses |= {
            n for n in os.listdir(harnesses_dir) if os.path.isdir(os.path.join(harnesses_dir, n))
        }

    global_states = global_cfg.get("modules")
    project_states = project_cfg.get("modules")
    global_states = global_states if isinstance(global_states, dict) else {}
    project_states = project_states if isinstance(project_states, dict) else {}

    disabled = set()
    for name, value in global_states.items():
        if name not in harnesses and project_states.get(name, value) is False:
            disabled.add(name)
    for name, value in project_states.items():
        if name not in harnesses and name not in global_states and value is False:
            disabled.add(name)
    # An unrecognised harness value falls back to opencode, as the shared
    # resolver does — subtracting an unknown name would disable every harness.
    selected = setting("harness")
    if selected not in harnesses:
        selected = "opencode"
    disabled |= harnesses - {selected}
    # The pre-1.26 spelling of the Ollama engine, until the 1.26.0 migration lands.
    codebase_provider = global_cfg.get("codebase_index_provider")
    if codebase_provider == "codebase-index":
        codebase_provider = "opencodebase-index"
    disabled.add(
        "codebase-memory" if codebase_provider == "opencodebase-index" else "opencodebase-index"
    )
    memory_provider = os.environ.get("DEVBOT_MEMORY_SEARCH_PROVIDER") or global_cfg.get("memory_search_provider")
    if memory_provider not in ("qmd", "mdctx", "md-search"):
        memory_provider = "md-search"
    for engine in ("qmd", "mdctx", "md-search"):
        if engine != memory_provider:
            disabled.add(engine)
    return disabled


def load_manifests(project_dir=None):
    base = os.path.join(DEV_BOT_ROOT, "src", "agentic")
    hooks = []
    if not os.path.isdir(base):
        return hooks
    disabled = disabled_modules(project_dir)
    for d in sorted(os.listdir(base)):
        # A module switched off must not run its hooks.
        if d in disabled:
            continue
        mf = os.path.join(base, d, "hooks.json")
        if not os.path.isfile(mf):
            continue
        try:
            data = json.load(open(mf))
        except Exception:
            continue
        for hook in data.get("hooks", []):
            hook["_module"] = os.path.join(base, d)
            hooks.append(hook)
    return hooks


def resolve(run, ctx):
    return [re.sub(r"\{(\w[\w-]*)\}", lambda m: ctx.get(m.group(1), ""), p) for p in run]


def quiet(cmd, cwd):
    subprocess.run(cmd, cwd=cwd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def deny(reason):
    # Claude Code's PreToolUse hook contract: the legacy top-level "decision"
    # field is not recognized (only approve/block, and the current schema uses
    # hookSpecificOutput.permissionDecision) — a plain {"decision":"deny"} is
    # silently IGNORED and the command runs. Emit the current schema so guards
    # actually block.
    print(json.dumps({
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": "Command blocked by guard rule: " + reason,
        },
    }))


def run_and_log(cmd, cwd, log_path, hook_id, forward=False):
    # Always write an entry when a hook with a declared log ran — formatters
    # print nothing on success (and only stderr on failure), so a stdout-only
    # gate left the declared format-*.log files never created and a broken
    # formatter silent (audit-55 FAIL). stdout on success, stderr + exit code
    # on failure, an explicit "ok (no output)" marker otherwise. `forward`
    # prints the stdout to the host as well, which is how a Stop decision
    # reaches Claude Code.
    try:
        if log_path:
            os.makedirs(os.path.dirname(log_path), exist_ok=True)
            ts = datetime.datetime.now(datetime.timezone.utc).isoformat()
            # Header FIRST: a hook that backgrounds the real work (the memory
            # reindex) writes to this same log before the entry is appended, so
            # a header written afterwards landed below the job's output (audit-80 N2).
            with open(log_path, "a") as f:
                f.write(f"[{ts}] {hook_id}\n")
        r = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
        text = (r.stdout or "").strip()
        err = (r.stderr or "").strip()
        if log_path:
            lines = []
            if text:
                lines.append(text)
            if err:
                lines.append("[stderr]")
                lines.append(err)
            if r.returncode != 0:
                lines.append(f"exit={r.returncode}")
            elif not lines:
                lines.append("ok (no output)")
            with open(log_path, "a") as f:
                f.write("\n".join(lines) + "\n\n")
        if forward and text:
            print(text)
    except Exception:
        pass


def run_hook(hook, ctx, worktree):
    # Route a hook's output to its declared "log" path when present, print it
    # to the host when the manifest sets "forward", else run quietly. Every
    # phase (file.edited, command.after, session.idle, session.created) must
    # honor the manifest's log field — audit-31 §5 found the non-post-file
    # phases discarding output unconditionally, so a session-start prune that
    # declared memory-index.log never wrote an entry and the self-heal looked
    # broken.
    cmd = resolve(hook["run"], ctx)
    log_path = hook.get("log")
    forward = bool(hook.get("forward"))
    if log_path or forward:
        run_and_log(
            cmd,
            worktree,
            os.path.join(worktree, log_path) if log_path else None,
            hook["id"],
            forward,
        )
    else:
        quiet(cmd, worktree)


def run_file_edits(file_path, worktree):
    for hook in load_manifests(worktree):
        if hook.get("event") != "file.edited" or not hook.get("run"):
            continue
        match = hook.get("match", {})
        if "file" in match and not re.search(match["file"], file_path):
            continue
        if "content" in match:
            try:
                head = open(file_path).read(4096)
                if not re.search(match["content"], head):
                    continue
            except Exception:
                continue
        run_hook(hook, {"module": hook["_module"], "worktree": worktree, "file": file_path}, worktree)


def resolve_worktree(data):
    """The project root every hook is keyed on.

    Claude Code's payload `cwd` is the session's live shell directory, which
    persists across Bash calls — keying log paths, guards and `git -C` on it
    made them drift into a stray nested `.agents/` tree once the shell left the
    project root (audit-80 FAIL-1). Prefer CLAUDE_PROJECT_DIR (the project
    root), then the enclosing git worktree, then the payload cwd.
    """
    env_root = (os.environ.get("CLAUDE_PROJECT_DIR") or "").strip()
    if env_root and os.path.isdir(env_root):
        return os.path.normpath(env_root)
    cwd = data.get("cwd") or os.getcwd()
    try:
        top = subprocess.check_output(
            ["git", "-C", cwd, "rev-parse", "--show-toplevel"],
            text=True, stderr=subprocess.DEVNULL,
        ).strip()
        if top:
            return top
    except Exception:
        pass
    return cwd


def main():
    phase = sys.argv[1] if len(sys.argv) > 1 else ""
    data = json.load(sys.stdin)
    worktree = resolve_worktree(data)
    write_session_marker(data)
    write_session_env(data)

    if phase == "session-arg":
        decision = inject_session_arg(data)
        if decision:
            print(decision)

    elif phase == "pre-tool":
        command = (data.get("tool_input") or {}).get("command") or ""
        tool_name = (data.get("tool_name") or "")
        for hook in load_manifests(worktree):
            if hook.get("event") != "command.before" or not hook.get("run"):
                continue
            # Match filtering (same semantics as run_file_edits): a hook scoped
            # to specific tools (e.g. guards' match.tool: ["bash","shell"]) must
            # not fire for every tool. Without this, a future second
            # command.before hook would silently run on every tool call.
            # Case-insensitive: Claude Code reports tool_name as "Bash" while
            # the manifest declares lowercase "bash".
            match = hook.get("match", {})
            if "tool" in match:
                allowed = {t.lower() for t in match["tool"]}
                if tool_name.lower() not in allowed:
                    continue
            ctx = {
                "module": hook["_module"],
                "worktree": worktree,
                "command": command,
                "global-config": os.path.join(DEV_BOT_ROOT, ".devbot.global.jsonc"),
                "project-config": os.path.join(worktree, ".devbot.project.jsonc"),
            }
            cmd = resolve(hook["run"], ctx)
            try:
                r = subprocess.run(cmd, cwd=worktree, capture_output=True, text=True)
            except Exception:
                # The guard tool failed to execute (missing interpreter/script,
                # transiently absent during a reinit rebuild). Claude Code's
                # PreToolUse contract treats a hook execution ERROR as "no
                # decision" → default-allow — so a blocking guard that cannot
                # run must fail CLOSED (audit-31 §2), not let the command
                # through.
                if hook.get("blocking"):
                    deny("guard temporarily unavailable (failed to execute)")
                    return
                continue
            if hook.get("blocking"):
                try:
                    parsed = json.loads(r.stdout or "{}")
                    if r.returncode != 0:
                        # Non-zero exit = the guard itself errored; no valid
                        # decision was produced. Fail closed.
                        deny("guard temporarily unavailable (exited %d)" % r.returncode)
                        return
                    if parsed.get("blocked"):
                        deny(parsed.get("message") or "guard rule")
                        return
                except Exception:
                    # Unparseable output from a blocking guard — no decision
                    # was produced. Fail closed rather than silently allow.
                    deny("guard temporarily unavailable (unparseable output)")
                    return

        decision = inject_agent_env(data, command)
        if decision:
            print(decision)

    elif phase == "post-file":
        file_path = (data.get("tool_input") or {}).get("file_path") or ""
        if file_path:
            run_file_edits(file_path, worktree)

    elif phase == "post-bash":
        command = (data.get("tool_input") or {}).get("command") or ""
        exit_code = (data.get("tool_output") or {}).get("exit_code")
        if isinstance(exit_code, (int, float)) and exit_code != 0:
            return
        try:
            hash_ = subprocess.check_output(
                ["git", "-C", worktree, "log", "-1", "--format=%H"],
                text=True, stderr=subprocess.DEVNULL,
            ).strip()
        except Exception:
            hash_ = ""
        for hook in load_manifests(worktree):
            if hook.get("event") != "command.after" or not hook.get("run"):
                continue
            match = hook.get("match", {})
            if "command" in match and not re.search(match["command"], command):
                continue
            run_hook(hook, {"module": hook["_module"], "worktree": worktree, "command": command, "hash": hash_}, worktree)

    elif phase == "stop":
        session_id = data.get("session_id") or "default"
        # The Stop payload names the transcript; a hook that reports on the
        # finished turn cannot read it otherwise.
        transcript = data.get("transcript_path") or ""
        for hook in load_manifests(worktree):
            if hook.get("event") != "session.idle" or not hook.get("run"):
                continue
            run_hook(
                hook,
                {
                    "module": hook["_module"],
                    "worktree": worktree,
                    "session-id": session_id,
                    "transcript": transcript,
                },
                worktree,
            )

    elif phase == "startup":
        for hook in load_manifests(worktree):
            if hook.get("event") != "session.created" or not hook.get("run"):
                continue
            run_hook(hook, {"module": hook["_module"], "worktree": worktree}, worktree)


if __name__ == "__main__":
    main()
