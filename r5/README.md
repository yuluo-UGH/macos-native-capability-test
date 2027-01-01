# macOS native runtime and packaging R5

This staging tree builds a generic synthetic app only. It contains no real product source, service endpoints or production configuration.

The candidate pins EasyTier `v2.7.0` to the same prerelease baseline currently referenced by the isolated R3 macOS build recipe. The workflow downloads the official x86_64 or aarch64 release asset at runtime, checks its published SHA-256 digest, and records the version and `file` architecture. It tests no-TUN, encrypted peer config with P2P-only, relay-data disabled, UPnP disabled and hole-punching disabled against loopback-only synthetic peers.

PyInstaller one-folder is selected for the first self-contained candidate because it bundles the Python interpreter and dependency closure into a normal macOS app bundle and is easier to inspect and debug than a one-file executable. Briefcase and embedded CPython remain documented alternatives. The native Swift Keychain helper and EasyTier binaries are placed inside the `.app` Resources. The test app is run with a stripped `PATH` to prove it does not resolve Python, Homebrew or Xcode at runtime.

The two-architecture workflow uses only public standard macOS runners, serial execution, manual dispatch, read-only repository permission and one first attempt. No workflow artifact action or paid large runner is used. Full job output is captured as the Actions log.

Run `bash scripts/run-r5.sh x86_64|arm64` on an Apple runner. The script creates disposable key material and certificates at runtime, exercises launchd with a temporary user LaunchAgent, and cleans up owned processes on exit. No network connection leaves the runner loopback except retrieval of public release/build dependencies.
