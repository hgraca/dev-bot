---
date: 2026-12-17
keywords: ["devbot", "command", "instructions", "auto-dev", "review"]
aliases: ["ask a question without stopping", "question path stop and wait"]
---

# A command's question path must say stop and wait for the reply

The `devbot:auto-dev` step 1 rewrite made an empty invocation reply `Understood, what is the task?`, and the Copilot review of the pull request raised a medium finding: the prose asked the question but never told the agent to end its turn and wait, so a model could read the rest of the command as permission to continue into refinement or work with an empty task. The cold-session `continue` re-ask branch had the same gap.

Every instruction that asks the user a question needs an explicit stop — "reply `…` and stop, waiting for the reply". Asking is not pausing: instruction prose must say what happens to control between the question and the answer. `src/agentic/devbot/tests/auto-dev_tests.bats` now pins the stop-and-wait wording so it cannot be dropped again.
