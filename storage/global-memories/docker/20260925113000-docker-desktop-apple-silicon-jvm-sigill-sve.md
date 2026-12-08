---
date: 2026-09-25
keywords: ["docker", "apple-silicon", "sigill", "jvm", "sve"]
trigger-on: ["java-container-arm64-crash", "docker-desktop-apple-silicon", "docker-sigill"]
---

## Java containers crash with SIGILL on Apple Silicon when Docker Desktop ≤4.38 mishandles prctl(PR_SVE_GET_VL)

On Apple Silicon (reported on M4 with macOS ≥15.2), Docker Desktop 4.37–4.38 broke `prctl(PR_SVE_GET_VL)` inside containers so it returns `-1`. OpenJDK (bug JDK-8345296 / JDK-8346189) used that `-1` as the SVE vector length without checking the error, concluded SVE was available, and executed SVE instructions the VM cannot run — a `SIGILL` in `java.lang.System.registerNatives()` during JVM bootstrap. Every Java process in the container dies, so images such as `opensearchproject/opensearch` (and any `eclipse-temurin`/`amazoncorretto`/GraalVM image) fail to start with a fatal-error dump (`JRE version: (21.0.6+7) … linux-aarch64`, "crash happened outside the Java Virtual Machine in native code") that looks like an application bug but is entirely environmental. It affects only the `Docker Desktop ≤4.38 + ARM64 + affected chip/macOS` combination, which is why one developer hits it while the rest of the team does not. Fix in order: upgrade Docker Desktop to ≥4.39.0 (the real fix, needs no config change) or switch to OrbStack. If stuck on an old Docker Desktop, set `_JAVA_OPTIONS=-XX:UseSVE=0` in the container environment — `OPENSEARCH_JAVA_OPTS` and `JAVA_TOOL_OPTIONS` do NOT reliably work because the crashing pre-start scripts (`JavaVersionChecker`, `install_demo_configuration.sh`) never read them; in a vendored/shared compose file this workaround cannot be applied per-developer, so prefer the upgrade. Tier-2: JVM 21.0.7+ (or Corretto 21.0.6.7.1+) carries the upstream fix.
