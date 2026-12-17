---
date: 2026-12-16
keywords: ["claude-code", "launchctl", "mcp", "env", "desktop-app"]
aliases: ["401 unauthenticated", "GUI app environment", "zshrc not loaded", "Claude app"]
trigger-on: ["mcp-env-header-token"]
---

## Claude desktop app sends an empty `${VAR}` MCP header because launchd never reads `~/.zshrc`

On macOS the Claude desktop app is started by launchd, so its process environment has none of the variables exported in `~/.zshrc`. An HTTP MCP server whose header is an env reference (`"headers": {"X-API-KEY": "${SOME_TOKEN}"}` in `~/.claude.json`) then connects and lists its tools normally, but every tool call fails (`401 unauthenticated`), while the same config works from a `claude` started in a terminal. Two things make it misleading: the server shows as connected (listing tools needs no auth), and the session's Bash tool _does_ see the variable because it runs through a snapshot of the user's login shell, so `echo $SOME_TOKEN` and fingerprint comparisons say the key is present and identical. Restarting the app does not help. Check the real process instead: `ps -E -ww -o command= -p <claude pid> | tr ' ' '\n' | grep -c '^SOME_TOKEN='` (0 in the app, 1 in the terminal session). Fix: `launchctl setenv SOME_TOKEN "$SOME_TOKEN"` from a terminal, verify with `launchctl getenv SOME_TOKEN | wc -c`, then quit the app fully (Cmd+Q) and reopen. It lasts until reboot; for permanence use a LaunchAgent that runs `launchctl setenv` at login. Pasting multi-line commands into zsh can add a trailing `\` that joins lines, so give the user the commands on one line.
