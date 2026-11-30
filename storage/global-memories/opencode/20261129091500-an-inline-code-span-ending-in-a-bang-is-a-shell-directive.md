---
date: 2026-11-29
keywords: ["opencode", "inline-shell-directive", "backtick", "code-span", "skill"]
aliases: ["inline shell directive", "bang before backtick", "claudecode inline command", "skill text executed as shell"]
---

## An inline code span that ends in an exclamation mark is a shell directive, not text

Markdown that a harness renders into a prompt — OpenCode and Claude Code both do — treats a single-backtick span as an **inline shell directive** when the closing backtick comes directly after an exclamation mark: the renderer closes the span at that pair and runs the text that follows as a command, so its output and errors (a "-bash: … command not found" line) land in what the model or the user reads. The trap appears when documenting git fixups, because the literal word `fixup` with its trailing bang is exactly what one wraps in backticks: the span ends on the bang, and the rest of the sentence is executed. Write that word bare, or keep the span open past the bang (the full commit subject does this naturally), and never let inline code in a command or skill body end on an exclamation mark. A repository that ships prompts enforces it with a grep over its commands and skills for an exclamation mark followed directly by a backtick, and that check reports as a lint failure even though the defect it prevents is a prompt executing its own prose.
