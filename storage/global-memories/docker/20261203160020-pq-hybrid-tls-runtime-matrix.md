---
date: 2026-12-03
keywords: ["docker", "openssl", "ml-kem", "tls", "node"]
aliases: ["post-quantum runtime matrix", "X25519MLKEM768"]
trigger-on: ["dockerfile-base-image", "tls-client-egress"]
---

## Which runtime images can do PQ-hybrid TLS, and how to prove it

Post-quantum key exchange (`X25519MLKEM768`, TLS 1.3 only) is a property of the TLS library, so the base image decides it. OpenSSL 3.5 is the floor: Debian bookworm ships 3.0 and rejects `-groups X25519MLKEM768` outright (`group 'X25519MLKEM768' cannot be set`), while trixie ships 3.5.x and offers the hybrid group **by default**. Node bundles its own OpenSSL: `node:22` (22.23.5) reports 3.5.9 and is ready, `node:16` reports 1.1.1 and is not. Go >= 1.24 puts `X25519MLKEM768` at the front of its default TLS 1.3 groups, so `golang:1.25` is ready with no config; Java is independent of the distro OpenSSL — Temurin JDK 25.0.5+ implements JEP 527 and negotiates it by default, so pin `25.0.5.x` rather than the floating `25-jdk`. Verify from inside the built image, never from the tag: `openssl s_client -connect <host>:443 -tls1_3 </dev/null` and read `Negotiated TLS1.3 group`, or for Java run a socket handshake with `-Djavax.net.debug=ssl:handshake`, or for Node print `process.versions.openssl`.
