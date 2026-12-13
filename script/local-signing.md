# Local macOS signing

Build the committed code in the shared macOS build worker:

```sh
script/build-local.sh
```

It relinks the app and the CLI every time and checks that both contain the current commit hash, so their versions match. The binaries are written to `.release`. Sign them on the host before installing them:

```sh
python3 script/sign-local.py /path/to/AeroSpace.app /path/to/aerospace
```

The script uses the available Developer ID Application certificate. Set `AEROSPACE_SIGNING_IDENTITY` to a certificate name or SHA-1 fingerprint to select another identity. `APPLE_SIGNING_IDENTITY` is also accepted. Renewed certificates with the same name are selected by fingerprint, matching the local ClawTab signer.

Keep the bundle identifier `bobko.aerospace`, the signing identity, and the installed path `/Users/tonis/workspace/_tools/AeroSpace.app` consistent across rebuilds. Certificate signing gives macOS a designated requirement that stays the same when the binary changes. Ad hoc signatures use the binary hash and require Accessibility approval again after changes. Switching from ad hoc signing to certificate signing requires a new approval once.

The signer verifies the bundle and CLI, rejects hash-based designated requirements, and leaves matching valid signatures unchanged. Signing and installation do not require recompilation.
