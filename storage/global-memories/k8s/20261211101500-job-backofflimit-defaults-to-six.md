---
date: 2026-12-11
keywords: ["k8s", "backoffLimit", "CronJob", "retries", "activeDeadlineSeconds"]
aliases: ["Job retries", "unset backoffLimit", "seven attempts", "job failed after 14 minutes"]
trigger-on: ["k8s-job-retry-budget"]
---

## An unset Job `backoffLimit` is six retries, not zero

`batch/v1` defaults `Job.spec.backoffLimit` to **6**: leave the field out and a failing Job still creates up to seven pods, with the controller's doubling backoff (roughly 10s, 20s, 40s, 80s, 160s, 320s between attempts). Reading an absent field as "no retries" inverts the intent — adding `backoffLimit: 2` to such a Job *reduces* resilience from six retries to two, which is the opposite of the fix it looks like. Two consequences when diagnosing or changing a Job or CronJob: the pod carrying the final error is the seventh attempt, so its own short duration says nothing about the run's; and `activeDeadlineSeconds`, not `backoffLimit`, is what really caps the attempt budget — six retries on a three-minute job consumed fourteen of a fifteen-minute deadline, and the Job gave up on the deadline boundary rather than on its retry count. To count attempts, read the pods' creation times or the `Created pod:` events, never one container's log. To give a Job more attempts than the default, raise `activeDeadlineSeconds` as well, or the extra retries never run.
