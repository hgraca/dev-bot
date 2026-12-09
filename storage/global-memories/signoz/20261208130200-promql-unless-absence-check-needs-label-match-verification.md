---
date: 2026-12-08
keywords: ["signoz", "promql", "unless", "cron"]
aliases: ["absent series alert", "never succeeded cron", "suspend guard"]
---

## A PromQL `unless` absence check must be verified against a healthy series before it ships

Detecting "this series has never existed" with `time() - kube_cronjob_created > N unless kube_cronjob_status_last_successful_time` only works if the two selectors produce **matching label sets**; when they do not, `unless` removes nothing and the created-age branch fires for every healthy object with a huge value — permanent paging. Verify before shipping, in this order: a healthy object must return zero points, an object with no success series must return points, and a positive control (same object, threshold `0`) must still fire so the guard is proven not to swallow real stalls. `unless` also needs a scope guard of its own: a suspended CronJob never succeeds by definition, so `(((unavailable-age > N) or (created-age > N unless success)) unless suspend == 1)` is required, or every deliberately stopped schedule alerts forever. Driving these through `signoz_execute_builder_query` with `compositeQuery.queries[{type:"promql", spec:{name, query}}]` (no `panelType`/`queryType` inside `compositeQuery`) takes seconds and is the only proof a static review can accept.
