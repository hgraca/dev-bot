#!/usr/bin/env python3
# =============================================================================
# src/agentic/sonarqube/render_compose.py
# Render one project's SonarQube MCP HTTP gateway compose to stdout.
#
# Internal helper — never a primary entry point. serve.mcp.sh runs it, writing
# the output to storage/sonarqube/<slug>/docker-compose.yml. Per-session
# credentials and preferences (token, org, toolsets, read-only) travel as
# per-request headers from the bridge, never in this shared definition.
#
# Every project gets its own service key (sonarqube-mcp-<slug>): compose keys a
# container on the project AND service labels, so a shared key would let one
# project's `up`/`down` replace or remove another project's gateway.
# =============================================================================

import argparse
import hashlib
import os
import re
import sys

SHARED_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", "_shared"))
sys.path.insert(0, SHARED_DIR)
from read_jsonc import load_jsonc  # noqa: E402

CONTAINER_PORT = 8080
STORAGE_VOLUME = "devbot-sonarqube-mcp-storage"
MOUNT_ROOT = "/app/mcp-workspace"

CONTAINER_ENV = (
    "SONARQUBE_URL",
    "SONARQUBE_PROJECT_KEY",
)


def fail(message: str) -> None:
    sys.stderr.write(f"FATAL: {message}\n")
    sys.exit(1)


def load(path: str):
    if not os.path.isfile(path):
        return {}
    try:
        return load_jsonc(path)
    except Exception as error:
        fail(f"cannot parse {path}: {error}")


def escape_dollars(value: str) -> str:
    return value.replace("$", "$$")


def quote(value: str) -> str:
    escaped = (
        value.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("$", "$$")
    )
    return f'"{escaped}"'


def fold(name: str) -> str:
    folded = re.sub(r"[^A-Za-z0-9._-]", "-", name)
    return folded or "project"


def short_hash(path: str) -> str:
    return hashlib.sha256(path.encode()).hexdigest()[:16]


def workspace_type(project_dir: str, global_config: str) -> str:
    for path in (os.path.join(project_dir, ".devbot.project.jsonc"), global_config):
        config = load(path)
        ws = config.get("workspace") if isinstance(config, dict) else None
        if isinstance(ws, dict) and ws.get("type"):
            return str(ws["type"])
    return "repo"


def registered_projects(global_config: str) -> list[str]:
    config = load(global_config)
    projects = config.get("projects") if isinstance(config, dict) else None
    if not isinstance(projects, list):
        return []
    out = []
    for entry in projects:
        if isinstance(entry, str) and os.path.isdir(entry):
            out.append(os.path.abspath(entry))
    return out


def workspace_mounts(project_dir: str, global_config: str) -> list[tuple[str, str]]:
    if workspace_type(project_dir, global_config) != "polyrepo":
        return [(project_dir, MOUNT_ROOT)]
    paths = sorted(set(registered_projects(global_config) + [project_dir]))
    names = {path: fold(os.path.basename(path)) for path in paths}
    counts: dict[str, int] = {}
    for name in names.values():
        counts[name] = counts.get(name, 0) + 1
    mounts = []
    for path in paths:
        name = names[path]
        if counts[name] > 1:
            name = f"{name}-{short_hash(path)}"
        mounts.append((path, f"{MOUNT_ROOT}/{name}"))
    return mounts


def render(args: argparse.Namespace, env: dict[str, str]) -> str:
    project_dir = os.path.abspath(args.project_dir)
    mount_enabled = env.get("SONARQUBE_WORKSPACE_MOUNT", "true") != "false"
    mode = env.get("SONARQUBE_WORKSPACE_MODE", "ro")
    if mode not in ("ro", "rw"):
        mode = "ro"

    lines = [
        "# Rendered by dev-bot — src/agentic/sonarqube/serve.mcp.sh (do not edit).",
        "name: devbot",
        "services:",
        f"  sonarqube-mcp-{args.slug}:",
        f"    image: {escape_dollars(args.image)}",
        "    pull_policy: missing",
        f"    container_name: dev-bot-sonarqube-mcp-{args.slug}",
        '    restart: "no"',
        "    init: true",
        "    ports:",
        f'      - "127.0.0.1:{args.port}:{CONTAINER_PORT}"',
        "    volumes:",
    ]
    if mount_enabled:
        for source, target in workspace_mounts(project_dir, args.global_config):
            lines += [
                "      - type: bind",
                f"        source: {quote(source)}",
                f"        target: {target}",
                f"        read_only: {'true' if mode == 'ro' else 'false'}",
            ]
    lines += [
        "      - type: volume",
        f"        source: {STORAGE_VOLUME}",
        "        target: /app/storage",
        "    environment:",
        "      SONARQUBE_TRANSPORT: http",
        "      SONARQUBE_HTTP_HOST: 0.0.0.0",
        f'      SONARQUBE_HTTP_PORT: "{CONTAINER_PORT}"',
    ]
    for key in CONTAINER_ENV:
        value = env.get(key, "")
        if value:
            lines.append(f"      {key}: {quote(value)}")
    lines += [
        "    labels:",
        '      com.devbot.ephemeral: "true"',
        "volumes:",
        f"  {STORAGE_VOLUME}:",
        f"    name: {STORAGE_VOLUME}",
        "",
    ]
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project-dir", required=True)
    parser.add_argument("--slug", required=True)
    parser.add_argument("--port", required=True)
    parser.add_argument("--image", required=True)
    parser.add_argument("--global-config", required=True)
    args = parser.parse_args()
    sys.stdout.write(render(args, dict(os.environ)))


if __name__ == "__main__":
    main()
