---
date: 2026-12-21
keywords: ["github-actions", "matrix", "composite-action", "php-version"]
aliases: ["unused matrix variable", "php-version default"]
trigger-on: ["github-actions-matrix-input-unused"]
---

## A workflow matrix value is not a pin until it reaches the action

A workflow can declare a pinned `php-version: "8.4.29"` in `strategy.matrix` and still run a floating patch: if the `uses: ./.github/actions/<setup>` call does not pass `php-version: ${{ matrix.php-version }}` under `with:`, the composite action's own `default:` (for example `"8.4"`) applies and the matrix value is silently ignored. The gap repeats in every other caller of the composite action — a second workflow (SonarQube, deploy) that invokes it without the input keeps its floating default too. After changing a matrix version, grep every `uses:` of the action and confirm each call passes the pin; a version bump in the matrix alone proves nothing about what CI actually installs.
