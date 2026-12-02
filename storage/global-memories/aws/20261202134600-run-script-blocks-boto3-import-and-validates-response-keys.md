---
date: 2026-12-02
keywords: ["aws", "run_script", "call_boto3", "boto3"]
aliases: ["Blocked import: boto3", "aws___run_script validation failed"]
see: ["aws/20261116121000-call-boto3-timestamps-are-strings.md", "aws/20261113114200-boto3-service-id-is-not-the-iam-action-prefix.md"]
---

## The AWS `run_script` sandbox forbids `import boto3`, and validates your response keys

Two rejections worth knowing before writing a script for `aws___run_script`:

- `import boto3` is a hard validation failure — *"Blocked import: boto3 … Use
  `await call_boto3(service_name=..., operation_name=..., params={...})`"*. There is no boto3
  client or `session` object; every call goes through `call_boto3`, awaited at module level.
- The same validator type-checks subscripts against the API model, so reading a key the operation
  does not model fails before the call runs: `data = r.get("data")` was rejected with
  *"`data` is not a valid field in the s3:ListObjectsV2 response"* — the response is the
  operation's own top-level keys (`Contents`, `KeyCount`, …), so read those directly. Use
  PascalCase operation names (`ListObjectsV2`, not `list_objects_v2`) to avoid an auto-correction
  warning.
