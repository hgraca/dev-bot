"""Server launchers, not tools: they exec node/docker, so never run them.

Invoking one for `mcp-meta` starts a real long-lived server — the SonarQube
launcher even spawns a container that outlives the killed client.
"""

# Repo-relative paths, the form `ROOT.glob("src/**/*.mcp.sh")` yields.
NO_META = {
    "src/agentic/chrome-devtools/serve.mcp.sh",
    "src/agentic/sonarqube/serve.mcp.sh",
}
