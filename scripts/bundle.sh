#!/bin/sh
# Builds build/Yapparrot.app.
#   YAPPARROT_SIGN_IDENTITY   certificate name from Keychain Access (default: ad-hoc)
# With ad-hoc signing, macOS treats every build as a new app, so it may ask for the
# Accessibility and Keychain permissions again after each rebuild.
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product YapparrotMac
bin="$(swift build -c release --show-bin-path)"
app="build/Yapparrot.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/YapparrotMac" "$app/Contents/MacOS/Yapparrot"
cp macos/Info.plist "$app/Contents/Info.plist"
identity="${YAPPARROT_SIGN_IDENTITY:--}"
if [ "$identity" = "-" ]; then
    codesign --force --sign - "$app"
else
    codesign --force --sign "$identity" --options runtime --entitlements macos/Yapparrot.entitlements "$app"
fi
codesign --verify --strict "$app"
echo "Built $app"
