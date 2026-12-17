---
date: 2026-12-17
keywords: ["auto-dev", "command", "arguments", "task"]
aliases: ["auto-dev asks for the task", "auto-dev no argument", "Understood, what is the task?"]
see: ["PDRs/20261023213258-workflows-and-check-ins.md"]
supersedes: ["PDRs/20261023213258-workflows-and-check-ins.md"]
---

## auto-dev asks for the task when none is given

Stakeholder decision of 2026-12-17. An invocation of `/devbot:auto-dev` with no argument asks for
the task immediately — `Understood, what is the task?` — instead of silently continuing an
assignment already in progress. When an assignment is in progress it is named in the question, so
answering `continue` resumes it from where it stopped; with none in progress, `continue` is
answered by asking again. Any other answer is resolved exactly as an argument would have been. This
reverses the no-argument rule recorded in `PDRs/20261023213258-workflows-and-check-ins.md` only.
