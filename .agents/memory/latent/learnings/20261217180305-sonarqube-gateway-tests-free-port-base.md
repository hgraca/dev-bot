---
date: 2026-12-17
keywords: ["sonarqube", "bats", "ports", "gateway", "tests"]
aliases: ["sonarqube test port 18600 failure", "gateway test ports busy"]
---

# The sonarqube gateway tests allocate a free port pair, never 18600

Five tests in `src/agentic/sonarqube/tests/sonarqube_tests.bats` failed locally while this session's sonarqube MCP gateways were running: the launcher skipped the occupied default base ports and allocated 18602 instead of 18600. A live session runs one gateway container per registered project, occupying the default base (`SONARQUBE_PORT_BASE`, 18600) and the next port — so tests pinning those literals fail on a developer machine during any session and pass only in clean CI.

The suite now picks a free consecutive port pair in `setup`, passes `SONARQUBE_PORT_BASE` in `_launch`, and asserts against `${PORT_BASE}` and `$((PORT_BASE + 1))`, including the two bind-listener python scripts which take the base as `sys.argv[2]`. Do not reintroduce the literal 18600/18601 in that file.
