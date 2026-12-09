---
date: 2026-11-25
keywords: ["docker", "docker commit", "entrypoint", "docker desktop", "pecl build"]
aliases: ["temporary image with one extension", "Docker Desktop hung"]
---

## docker commit from a container started with --entrypoint overwrites the image's ENTRYPOINT and CMD

To add one PECL extension to an existing image without a full rebuild, `docker run --name tmp --user root --entrypoint sh IMAGE -c 'install-php-extensions X'` then `docker commit tmp NEWTAG` works, but the committed image keeps `sh -c ...` as its entrypoint/cmd, so compose then fails to start php-fpm. Re-commit with the original config: `docker commit --change 'ENTRYPOINT ["docker-php-entrypoint"]' --change 'CMD ["php-fpm"]' --change 'WORKDIR /app'`. `install-php-extensions` skips an extension that is already loaded ("Module already installed"), so remove its `conf.d/docker-php-ext-X.ini` first. Also never run two images that compile gRPC from PECL at the same time on Docker Desktop (10 CPU / 12 GB VM): the daemon stopped answering and the VM had to be restarted.
