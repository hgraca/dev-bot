---
date: 2026-12-10
keywords: ["signoz", "alertOnAbsent", "alerts", "no-data", "v2alpha1"]
aliases: ["[No data] alert fires after editing a rule", "absentFor ignored on rule replacement"]
trigger-on: ["signoz-alert-rule", "signoz-absent-alert"]
---

## `alertOnAbsent` pages `[No data]` the moment a rule is replaced, `absentFor` notwithstanding

On a v2alpha1 metric rule, `alertOnAbsent: true` with `absentFor: 30` fired as `[No data]` within 40 seconds of the rule being updated by the content importer, while the source metric was continuous across the window and well clear of its threshold. The replaced rule starts with no complete evaluation window, and that is what absence means to it; the instance resolves itself once the window fills. The practical consequences: every edit of a rule with absence alerting enabled pages the team once, and `absentFor` is not the delay it appears to be at that moment. So absence alerting should not be used as the liveness check for the pipeline that feeds the rule — an alert whose data source dies with the collector cannot report the collector's death, and the page it does emit is noise. Verify a new or edited rule by reading `signoz_list_alerts` for `[No data]` instances immediately after apply, not only by reading the rule definition back: a rule can be perfectly configured and still be paging.
