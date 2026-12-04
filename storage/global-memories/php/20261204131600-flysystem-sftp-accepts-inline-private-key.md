---
date: 2026-12-04
keywords: ["php", "flysystem", "sftp", "privateKey"]
aliases: ["sftp key from env var", "inline PEM flysystem"]
trigger-on: ["flysystem-sftp-credentials"]
---

## flysystem-sftp takes the private key contents, not only a path

`League\Flysystem\PhpseclibV3\SftpConnectionProvider::loadPrivateKey()` special-cases its input: if the value is an existing file it reads it, otherwise it hands the string straight to `PublicKeyLoader::load($privateKey, $passphrase)`. So `'privateKey' => $pemContents` is valid — which makes a key deliverable as an environment variable or a secret-store value, with no file on disk and no mount.

Two consequences. A path that does not exist is not detected as a path: it fails later as `UnableToLoadPrivateKey` from the parser, so the error names the key, not the missing file. And an **empty string** passed as `privateKey` also reaches the parser and throws there — a fallback expression resolving the key source must treat `''` as unset, not pass it through.
