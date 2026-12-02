---
date: 2026-12-02
keywords: ["amplitude", "mcp", "region", "builder-skills", "service-account"]
aliases: ["amplitude module", "mcp.eu.amplitude.com"]
---

# Amplitude module: two regional hosts and two vendored skill groups

Amplitude runs two hosted MCP servers, one per data-residency region:
`https://mcp.amplitude.com/mcp` (US) and `https://mcp.eu.amplitude.com/mcp` (EU). The wrong host
does not error — OAuth fails and the client lists no projects — which is why `init.sh` validates
`amplitude.host` and registers nothing on an unknown value instead of guessing. `amplitude.host`
defaults to `eu` (GET-E's residency), and the token endpoint for service accounts lives on the
same host at `/token`.

The server is `amplitude-<region>`, never `amplitude`: OpenCode keys MCP authentication by server
name, so one shared key would let an EU project and a US project overwrite each other's
credential. The same reasoning is why `netsuite` ships `netsuite-<account>`.

Skills are vendored, not written. `amplitude/builder-skills` groups its skills into
`analytics-skills/` (12), `engineering-skills/` (3), `product-skills/`, `execution-skills/` and
five marketing/sales groups; only the first two are imported, as two alias entries over one
clone. `instrument-pr` in `engineering-skills` is the diff→taxonomy instrumentation flow that the
MIT-licensed `mcp-marketplace` splits across five skills. That repo also ships
`monitor-experiments/SKILL.MD` with an uppercase extension, which is invisible to a case-sensitive
skill harvest.

Licensing note: `builder-skills` carries no LICENSE file and no licence line in its README, unlike
the MIT `mcp-marketplace`. The clone lands in gitignored `vendor/` so nothing is redistributed,
but the position is unstated upstream.
