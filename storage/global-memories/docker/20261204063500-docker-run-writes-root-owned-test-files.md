---
date: 2026-12-04
keywords: ["docker", "bats", "test-teardown", "--user", "bind-mount"]
aliases: ["root-owned files in BATS_TEST_TMPDIR", "rm permission denied after docker run", "container writes as root into the test tmpdir"]
trigger-on: ["docker-in-tests", "bats-docker-fixture"]
---

## A `docker run` that writes into a bind-mounted test directory leaves files the runner cannot delete

A test that mounts its temp directory into a container and lets the container create files gets them owned by `root` (the image's default uid). The host-side `rm -rf` in the harness teardown then fails with `Permission denied`, and the failure surfaces as a suite error long after the test itself passed — CI reported `rm: cannot remove '…/install-target/bin/install.sh': Permission denied` against a test that was green locally. A userns-remapped local daemon can hide it; GitHub's runners do not. Run the container as the invoking user (`--user "$(id -u):$(id -g)"`) and give it a writable `HOME` inside the mount (`-e HOME=/work/home`, with that directory pre-created), so every write carries the runner's ownership. Verified: without `--user` the created file shows `uid 0`, with it `uid 1000`.
