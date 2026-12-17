#!/bin/sh
# Builds build/SpillQuill.app.
#   SPILLQUILL_SIGN_IDENTITY   certificate name from Keychain Access, or - for ad-hoc
#                              (default: "SpillQuill Local Signing" if there is one, else ad-hoc)
# With ad-hoc signing, macOS treats every build as a new app, so the Accessibility and Microphone
# permissions stop working after each rebuild. Any certificate of your own, even self-signed, avoids that.
#   SPILLQUILL_VERSION, SPILLQUILL_BUILD   replace the version and build number in Info.plist
#   SPILLQUILL_PROFILE                     a Developer ID provisioning profile from Apple, which allows iCloud. Without it,
#                                          the app does not offer to sync
#   SPARKLE_PUBLIC_KEY                     the key that verifies updates. Without it, the app does not update itself
#   SPILLQUILL_APP                         where to put the app (default: build/SpillQuill.app)
set -eu
cd "$(dirname "$0")/.."
# Swift packages record the oldest supported macOS as the SDK, but macOS only gives Liquid Glass to apps
# that were built with the SDK of macOS 26 or later. So record the real one.
sdk="$(xcrun --sdk macosx --show-sdk-version)"
swift build -c release --product SpillQuillMac \
    -Xlinker -platform_version -Xlinker macos -Xlinker 15.0 -Xlinker "$sdk" \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks
bin="$(swift build -c release --show-bin-path)"
app="${SPILLQUILL_APP:-build/SpillQuill.app}"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/SpillQuillMac" "$app/Contents/MacOS/SpillQuill"
cp macos/Info.plist "$app/Contents/Info.plist"
cp macos/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
plutil -replace CFBundleShortVersionString -string "${SPILLQUILL_VERSION:-0.0.0-dev}" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "${SPILLQUILL_BUILD:-1}" "$app/Contents/Info.plist"
if [ -n "${SPARKLE_PUBLIC_KEY:-}" ]; then
    plist="$app/Contents/Info.plist"
    plutil -insert SUPublicEDKey -string "$SPARKLE_PUBLIC_KEY" "$plist"
    plutil -insert SUFeedURL -string https://joanfabregat.github.io/spillquill/appcast.xml "$plist"
    # The app decides when to look for updates, and the user when to install them.
    plutil -insert SUEnableAutomaticChecks -bool false "$plist"
    plutil -insert SUAllowsAutomaticUpdates -bool false "$plist"
fi
# The app cannot start without Sparkle, with or without a key. The app is only for Apple silicon and has no
# sandbox, so it needs no Intel code and no XPC services. The other folders are for building only.
sparkle="$app/Contents/Frameworks/Sparkle.framework"
mkdir -p "$app/Contents/Frameworks"
ditto --arch arm64 "$bin/Sparkle.framework" "$sparkle"
for part in XPCServices Headers PrivateHeaders Modules; do
    rm -rf "$sparkle/$part" "$sparkle/Versions/B/$part"
done
# The licenses of the code that is built into the app ask for this.
licenses="$app/Contents/Resources/Licenses"
mkdir -p "$licenses/FluidAudio" "$licenses/Sparkle"
cp -R .build/checkouts/FluidAudio/LICENSE .build/checkouts/FluidAudio/ThirdPartyLicenses "$licenses/FluidAudio"
cp .build/checkouts/Sparkle/LICENSE "$licenses/Sparkle"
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
options="--timestamp --options runtime"
[ "$identity" != "-" ] || options=""
# Sign the inner code first, because each signature covers what is inside.
for code in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle"; do
    codesign --force --sign "$identity" $options "$code"
done
# With the hardened runtime, macOS only loads frameworks from the same Apple developer team as the app. A
# self-signed certificate has no team, so there the app has to go without, or it would not start.
if codesign --display --verbose "$sparkle" 2>&1 | grep -q "^TeamIdentifier=not set"; then
    options="${options%--options runtime}"
fi
[ "$identity" = "-" ] || options="$options --entitlements $entitlements"
codesign --force --sign "$identity" $options "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
