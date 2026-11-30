---
date: 2026-11-29
keywords: ["k8s", "cronjob", "idempotence", "token", "private-ca"]
aliases: ["seeder restarts deployments every minute", "token probe fails inside a pod"]
---

## A token probe that runs inside a pod mints a new token every run

A seeder that reuses the credential its app already holds, but first proves it with `curl -H "Authorization: token …" https://<service>/api/v1/user`, behaves differently on a laptop and in a pod: the service is signed by a private CA that the container does not trust, so the probe fails, the "mint a fresh token" branch runs, the secret changes, and every resource that reads it is restarted. On a one-minute CronJob that is a restart loop — the pod is always younger than the run, and any test that asserts a settled cluster fails intermittently. The probe is the defect, not the reuse: a long-lived token needs no liveness check at this point, because the work it is used for fails loudly and immediately if it is dead. Reuse the stored value, and make the *use* the check — a failed clone or API call aborts the seed with a message. Verify idempotence by running the seed twice: the second run must say it has nothing to change, and a diff of the secret's keys (not its values) must be empty.
