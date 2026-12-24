---
date: 2026-12-24
keywords: ["devbot", "work-item-archive", "work-item", "work", "naming"]
aliases: ["no work-item root named", "legacy work item folder name"]
---

## `work-item-archive` and `work-item-promote` refuse roots whose folder name lacks the `YYYYMMDD-HHMMSS-` stamp

`work_item.py` matches a work-item root name against `^\d{8}-\d{6}-` (`ROOT_STAMP`), so a legacy root named `YYYYMMDDHHMMSS-slug` — timestamp written without the inner dash, as older tooling produced — is reported as `no work-item root named … under …/work/{todo,active}` for a bare name and for an absolute path alike. Rename the folder inside `work/active/` to the current form (`YYYYMMDD-HHMMSS-01-slug`) and the call succeeds; the tool then performs the state move itself.
