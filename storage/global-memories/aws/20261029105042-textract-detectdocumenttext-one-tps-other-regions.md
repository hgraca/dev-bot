---
date: 2026-10-29
keywords: ["aws", "textract", "service-quotas", "ocr", "throughput"]
aliases: ["ProvisionedThroughputExceededException", "DetectDocumentText throttling"]
trigger-on: ["aws-textract-client-config", "ocr-rate-limit"]
---

## Textract DetectDocumentText is 1 TPS outside the upgraded regions

AWS documents synchronous `DetectDocumentText` throughput per account as 25 TPS in us-east-1/us-west-2, 10 TPS in us-east-2, 5 TPS in eu-west-1 and ap-south-1, and **1 TPS in the catch-all "Other Regions" column** — which includes eu-central-1. A single two-page scanned document issued as two back-to-back calls therefore already collides with the quota, and a handful of concurrent uploads produces a burst of `ProvisionedThroughputExceededException` rather than a gradual slowdown. Before tuning retries, check which column your region falls in: a retry policy that fixes a 25 TPS region will still serialise badly at 1 TPS, and the durable fix is a Service Quotas increase (the `AWSReservedSSO_BackendAccess` role lacks `servicequotas:ListServiceQuotas`, so the applied value has to be read from the console). Set the AWS SDK retry mode to `adaptive` for these calls — unlike `standard` it adds client-side rate limiting that spaces requests to fit the observed quota instead of colliding and backing off.
