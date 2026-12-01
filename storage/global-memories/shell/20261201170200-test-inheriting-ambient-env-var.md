---
date: 2026-12-01
keywords: ["shell", "bats", "ci", "environment"]
aliases: ["ambient env in tests", "DEV_BOT_ROOT in CI", "passes locally fails in CI"]
trigger-on: ["bats-environment-hermeticity", "ci-env-var-in-test"]
---

## A test that resolves a path from an ambient env var passes locally and fails in CI

Two refusal tests in a sandbox asserted that a script exits when its library is broken — but the script prefers `$DEV_BOT_ROOT` over its own location, and CI exports `DEV_BOT_ROOT` while a local shell does not. Locally the sandbox was the only source, so the test failed correctly; in CI the script loaded the *repository's* library and the test asserted against the wrong file. The failure reads as a product bug, not a test bug. Rule: a test that exercises path resolution must control the resolution — `env -u DEV_BOT_ROOT` when the sandbox must win, and a separate case that sets it explicitly when the ambient branch is what you mean to pin. Run the suite once with the variable exported before believing a green local run: the local shell's cleanliness is the difference.
