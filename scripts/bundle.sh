#!/bin/sh
# Builds build/SpillQuill.app.
#   SPILLQUILL_SIGN_IDENTITY   certificate name from Keychain Access, or - for ad-hoc
#                              (default: "SpillQuill Local Signing" if there is one, else ad-hoc)
# With ad-hoc signing, macOS treats every build as a new app, so the Accessibility and Microphone
# permissions stop working after each rebuild. Any certificate of your own, even self-signed, avoids that.
#   SPILLQUILL_VERSION, SPILLQUILL_BUILD   replace the version and build number in Info.plist
#   SPILLQUILL_PROFILE                     a Developer ID provisioning profile from Apple, which allows iCloud. Without it,
#                                          the app does not offer to sync
#   SPILLQUILL_APP                         where to put the app (default: build/SpillQuill.app)
set -eu
cd "$(dirname "$0")/.."
# Swift packages record the oldest supported macOS as the SDK, but macOS only gives Liquid Glass to apps
# that were built with the SDK of macOS 26 or later. So record the real one.
sdk="$(xcrun --sdk macosx --show-sdk-version)"
swift build -c release --product SpillQuillMac \
    -Xlinker -platform_version -Xlinker macos -Xlinker 15.0 -Xlinker "$sdk"
bin="$(swift build -c release --show-bin-path)"
app="${SPILLQUILL_APP:-build/SpillQuill.app}"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/SpillQuillMac" "$app/Contents/MacOS/SpillQuill"
cp macos/Info.plist "$app/Contents/Info.plist"
cp macos/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
plutil -replace CFBundleShortVersionString -string "${SPILLQUILL_VERSION:-0.0.0-dev}" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "${SPILLQUILL_BUILD:-1}" "$app/Contents/Info.plist"
# The licenses of the code that is built into the app ask for this.
licenses="$app/Contents/Resources/Licenses/FluidAudio"
mkdir -p "$licenses"
cp -R .build/checkouts/FluidAudio/LICENSE .build/checkouts/FluidAudio/ThirdPartyLicenses "$licenses"
chmod -R u+w "$licenses"
local_identity="SpillQuill Local Signing"
security find-identity -p codesigning | grep -q "\"$local_identity\"" || local_identity="-"
identity="${SPILLQUILL_SIGN_IDENTITY:-$local_identity}"
entitlements="$(mktemp)"
trap 'rm -f "$entitlements" "$entitlements.profile"' EXIT
cp macos/SpillQuill.entitlements "$entitlements"
if [ -n "${SPILLQUILL_PROFILE:-}" ]; then
    # macOS refuses to start an app that claims more than its profile allows.
    security cms -D -i "$SPILLQUILL_PROFILE" -o "$entitlements.profile"
    allowed() { /usr/libexec/PlistBuddy -c "Print :Entitlements:$1" "$entitlements.profile"; }
    team="$(allowed com.apple.developer.team-identifier)"
    id="$team.$(plutil -extract CFBundleIdentifier raw macos/Info.plist)"
    [ "$(allowed com.apple.application-identifier)" = "$id" ] || { echo "The profile is for another app" >&2; exit 1; }
    allowed com.apple.developer.ubiquity-kvstore-identifier > /dev/null || { echo "No iCloud in the profile" >&2; exit 1; }
    for entry in application-identifier:"$id" developer.team-identifier:"$team" developer.ubiquity-kvstore-identifier:"$id"; do
        /usr/libexec/PlistBuddy -c "Add :com.apple.${entry%%:*} string ${entry#*:}" "$entitlements"
    done
    cp "$SPILLQUILL_PROFILE" "$app/Contents/embedded.provisionprofile"
fi
if [ "$identity" = "-" ]; then
    codesign --force --sign - "$app"
else
    codesign --force --timestamp --sign "$identity" --options runtime --entitlements "$entitlements" "$app"
fi
codesign --verify --strict "$app"
echo "Built $app"
