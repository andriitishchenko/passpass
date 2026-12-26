#!/bin/bash
# Builds a signed universal installer package that puts passpass into /usr/local/bin.
# Usage: scripts/package.sh VERSION     Result: .build/package/passpass-VERSION.pkg
# APP_IDENTITY and INSTALLER_IDENTITY override the Developer ID certificates (name or SHA-1).
# Set NOTARY_KEY (path to the .p8), NOTARY_KEY_ID and NOTARY_ISSUER to notarize and staple.
# All of these are read from .env in the repository root if it exists.
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:?usage: scripts/package.sh VERSION}"
if [ -f .env ]; then . ./.env; fi
app_identity="${APP_IDENTITY:-Developer ID Application}"
installer_identity="${INSTALLER_IDENTITY:-Developer ID Installer}"
out=".build/package"
pkg="$out/passpass-$version.pkg"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

archs=(--arch arm64 --arch x86_64)
swift build -c release --product passpass "${archs[@]}"
bin="$(swift build -c release "${archs[@]}" --show-bin-path)/passpass"
mkdir -p "$out" "$work/root"
install -m 755 "$bin" "$work/root/passpass"
codesign --force --options runtime --timestamp --identifier passpass --sign "$app_identity" "$work/root/passpass"

pkgbuild --root "$work/root" --install-location /usr/local/bin \
  --identifier io.github.andriitishchenko.passpass --version "$version" "$work/passpass.pkg"
plutil -create xml1 "$work/requirements.plist"
plutil -insert os -json '["14.0"]' "$work/requirements.plist"
plutil -insert arch -json '["arm64","x86_64"]' "$work/requirements.plist"
productbuild --synthesize --product "$work/requirements.plist" --package "$work/passpass.pkg" "$work/distribution.xml"
productbuild --distribution "$work/distribution.xml" --package-path "$work" \
  --timestamp --sign "$installer_identity" "$pkg"

if [ -n "${NOTARY_KEY:-}" ]; then
  xcrun notarytool submit "$pkg" --wait \
    --key "$NOTARY_KEY" --key-id "${NOTARY_KEY_ID:?}" --issuer "${NOTARY_ISSUER:?}"
  xcrun stapler staple "$pkg"
else
  echo "Not notarized: NOTARY_KEY is not set."
fi
echo "Built $pkg"
