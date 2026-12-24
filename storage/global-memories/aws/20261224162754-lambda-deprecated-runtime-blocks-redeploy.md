---
date: 2026-12-24
keywords: ["aws", "lambda", "runtime", "deprecation", "sam"]
aliases: ["nodejs12.x blocks create update", "Lambda blocks function creation", "deprecated runtime redeploy fails"]
---

## Lambda blocks create and update for deprecated runtimes — redeploying an old SAM template fails

A Lambda function keeps running on a deprecated runtime, but `CreateFunction` and `UpdateFunctionConfiguration` are blocked for it once the runtime passes its deprecation date (AWS: "Lambda blocks function creation and updates for functions using deprecated runtimes"). A SAM/CloudFormation deploy that copies an old template verbatim — e.g. `Runtime: nodejs12.x` — therefore fails even though the live function still works. Before replicating or redeploying an existing function, read its deployed `Runtime` from `GetFunctionConfiguration` and bump the template to a supported runtime (e.g. `nodejs20.x` / `nodejs22.x`) first.
