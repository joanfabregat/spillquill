#!/bin/sh
# Builds build/release/SpillQuill-<version>.dmg, ready to download.
#   scripts/package.sh 0.1.0-beta.1
#   SPILLQUILL_SIGN_IDENTITY   a "Developer ID Application" certificate, or - for a trial run (default: -)
#   NOTARY_KEY_FILE, NOTARY_KEY_ID, NOTARY_ISSUER_ID
#                              App Store Connect API key. Without it, the image is not notarized, and macOS
#                              warns whoever downloads it.
set -eu
cd "$(dirname "$0")/.."
version="${1:?Usage: scripts/package.sh <version>}"
identity="${SPILLQUILL_SIGN_IDENTITY:--}"
out="build/release"
image="$out/SpillQuill-$version.dmg"
rm -rf "$out"
mkdir -p "$out/image"

SPILLQUILL_VERSION="$version" SPILLQUILL_SIGN_IDENTITY="$identity" SPILLQUILL_APP="$out/image/SpillQuill.app" \
    scripts/bundle.sh
ln -s /Applications "$out/image/Applications"
hdiutil create -quiet -volname SpillQuill -srcfolder "$out/image" -fs HFS+ -format UDZO "$image"

if [ "$identity" = "-" ]; then
    echo "Built $image for a trial run: not signed for distribution."
    exit 0
fi
codesign --force --timestamp --sign "$identity" "$image"
if [ -z "${NOTARY_KEY_FILE:-}" ]; then
    echo "Built $image: signed, but not notarized."
    exit 0
fi
xcrun notarytool submit "$image" --wait --timeout 30m \
    --key "$NOTARY_KEY_FILE" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID"
# Fails if Apple did not approve the image.
xcrun stapler staple "$image"
spctl --assess --type open --context context:primary-signature --verbose "$image"
echo "Built $image: signed and notarized."
