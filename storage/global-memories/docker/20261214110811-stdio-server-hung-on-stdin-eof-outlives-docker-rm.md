---
date: 2026-12-14
keywords: ["docker", "stdin", "stdin-eof", "orphan-container", "docker-run"]
aliases: ["orphaned docker run container", "container survives client exit", "docker rm never fires"]
trigger-on: ["docker-run-rm-stdin-eof"]
---

## A stdio server that ignores stdin EOF outlives `docker run --rm`

`docker run --init --rm -i` removes the container only once its process exits, so a server that does not exit on stdin EOF outlives the client that started it. Observed shape: the attached client is killed abruptly, the daemon closes the container's stdin, the server receives EOF during initialization, its shutdown attempt fails (a `CancellationException` from the backend initialiser), and the JVM keeps running on non-daemon threads — the `docker run` process is gone but the container stays up, and each repeated launch leaves another one. Diagnose it by listing `docker ps --filter ancestor=<image>` and comparing against `pgrep -af 'docker run.*<image>'`: a container with no live client is an orphan. Fix at the launcher: never `exec docker` when the server's EOF handling is unproven — give the container a name and trap `EXIT INT TERM HUP` to `docker rm -f <name>`, keeping stdin attached (`<&0`) when the run is backgrounded.
