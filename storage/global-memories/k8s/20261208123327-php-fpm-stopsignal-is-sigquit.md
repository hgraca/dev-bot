---
date: 2026-12-07
keywords: ["k8s", "stopsignal", "sigquit", "sigterm", "php-fpm"]
aliases: ["container stop signal", "sigquit instead of sigterm"]
trigger-on: ["container-stop-signal", "worker-supervisor", "graceful-shutdown"]
---

## A php-fpm-derived container is stopped with SIGQUIT, not SIGTERM

Kubernetes does not always send SIGTERM on termination: containerd honours the image's `STOPSIGNAL`, and every `php:*-fpm` image declares `STOPSIGNAL SIGQUIT`. A container built FROM it is stopped with **SIGQUIT**, and a non-interactive `sh` ignores that signal — a supervisor trapping only TERM/INT never runs its handler, nothing drains, nothing logs, and the pod waits out `terminationGracePeriodSeconds` until SIGKILL (120 s in production, 30 s on staging, both observed).

Confirm with `docker image inspect <img> --format '{{.Config.StopSignal}}'`, or send a probe pod TERM/QUIT/HUP and see which arrives (`GOT-QUIT` one second after `kubectl delete pod` is the tell). Fix by trapping QUIT — and HUP — alongside TERM/INT wherever the process is supervised. Diagnostic order matters: when a terminating container logs no shutdown line at all, suspect the signal before the application.
