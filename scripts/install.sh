#!/bin/bash
# Builds, signs and installs passpass. A stable signature keeps keychain access after rebuilds.
# Usage: scripts/install.sh [directory]   SIGN_IDENTITY overrides the certificate.
set -euo pipefail
cd "$(dirname "$0")/.."
dir="${1:-$HOME/.local/bin}"
swift build -c release
bin="$(swift build -c release --show-bin-path)/passpass"
identity="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Developer ID Application|Apple Development/ {print $2; exit}')}"
if [ -z "$identity" ]; then
  identity="-"
  echo "No signing certificate: run 'passpass set' again after every rebuild."
fi
codesign --force --options runtime --identifier passpass --sign "$identity" "$bin"
mkdir -p "$dir"
install -m 755 "$bin" "$dir/passpass"
echo "Installed $dir/passpass"
