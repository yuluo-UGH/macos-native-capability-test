#!/bin/bash
set -euo pipefail
EXPECTED="${1:?expected x86_64 or arm64}"
ACTUAL="$(uname -m)"
[[ "$EXPECTED" == "$ACTUAL" ]] || { echo "ARCH_MISMATCH expected=$EXPECTED actual=$ACTUAL" >&2; exit 2; }
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
xcrun swiftc -O -framework Security "$ROOT/KeychainAgent.swift" -o "$TMP/keychain-agent"
python3 "$ROOT/probe.py" "$TMP/keychain-agent"
echo "SYNTHETIC_NATIVE_PASS arch=$ACTUAL macos=$(sw_vers -productVersion)"
