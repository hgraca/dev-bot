---
date: 2026-11-23
keywords: ["aws", "codebuild", "amazonlinux standard 5.0", "ecr get-login", "runtime-versions"]
aliases: ["AL2023 codebuild image", "Unknown runtime named docker"]
---

## Moving a CodeBuild project from `amazonlinux-x86_64-standard:4.0` to `5.0` breaks three buildspec idioms

`standard:5.0` is Amazon Linux 2023 with Docker 29.9.2 and AWS CLI v2, and an old docker-building buildspec written for AL2 fails in sequence: (1) `install.runtime-versions: docker: 20` fails in DOWNLOAD_SOURCE with `YAML_FILE_ERROR Unknown runtime named 'docker'` — Docker is no longer a selectable runtime; delete the `runtime-versions` block. (2) `$(aws ecr get-login --region … --no-include-email)` fails with `Found invalid choice 'get-login'` (exit 252) because CLI v2 removed it; use `aws ecr get-login-password --region <r> | docker login --username AWS --password-stdin <acct>.dkr.ecr.<r>.amazonaws.com`. (3) A manual `nohup /usr/local/bin/dockerd … &` is redundant in privileged mode — the image already runs dockerd (log: `process with PID 6 is still running`); it fails harmlessly, keep only the `until docker info` wait. Upgrade when you need a newer BuildKit (e.g. `RUN --mount=type=secret,env=`). Docker/buildx versions per image are in the public `aws/aws-codebuild-docker-images` repo (`al/x86_64/standard/<v>/Dockerfile`, `DOCKER_VERSION`), not in the AWS docs; confirm in the build with `docker version`.
