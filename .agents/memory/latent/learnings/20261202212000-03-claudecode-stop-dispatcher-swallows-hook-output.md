---
date: 2026-12-02
keywords: ["claudecode", "on-hooks", "stop-hook", "forward", "hook-output"]
---

# The Claude Code Stop dispatcher swallows a manifest hook's stdout

The `Stop` hook registered in `src/harnesses/claudecode/hooks.json` is `on-hooks.py stop`, not the module script it runs. That dispatcher sent every manifest hook's output to `run_and_log` when the hook declared `log`, and to `quiet()` (`stdout=DEVNULL`) otherwise. A hook whose stdout **is** the host's answer — `hookSpecificOutput` with `additionalContext`, or a `decision` — therefore never reached Claude Code, while a test calling the script directly passed.

## The fix

`run_hook` honours `"forward": true` on the manifest hook: the command still runs captured (so `log` is written when declared) and its trimmed stdout is printed to the dispatcher's stdout. `run_and_log` takes the flag rather than a second output path, keeping one writer and the header-before-run ordering that audit-80 N2 depends on.

## Testing rule

Test the hook through `on-hooks.py stop` with a real payload, not the script alone. `src/agentic/agent-communication/tests/claudecode_idle_tests.bats` runs the real dispatcher over a real transcript; flipping `forward` to `false` makes it fail, which is the only proof the flag carries the output.
