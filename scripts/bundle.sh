#!/bin/sh
# Builds build/SpillQuill.app, or build/store/SpillQuill.app for the Mac App Store edition.
#   SPILLQUILL_EDITION         full (default), or store
#   SPILLQUILL_SIGN_IDENTITY   certificate name from Keychain Access, or - for ad-hoc
#                              (default: "SpillQuill Local Signing" if there is one, else ad-hoc)
# With ad-hoc signing, macOS treats every build as a new app, so the Accessibility and Microphone
# permissions stop working after each rebuild. Any certificate of your own, even self-signed, avoids that.
#   SPILLQUILL_VERSION, SPILLQUILL_BUILD   replace the version and build number in Info.plist
#   SPILLQUILL_PROFILE                     a provisioning profile from Apple, which allows iCloud. Without it,
#                                          the app does not offer to sync
#   SPILLQUILL_APP                         where to put the app (default: as above)
set -eu
cd "$(dirname "$0")/.."
edition="${SPILLQUILL_EDITION:-full}"
case "$edition" in
    full) scratch=".build"; app="${SPILLQUILL_APP:-build/SpillQuill.app}"; set -- ;;
    # A folder of its own, so that going from one edition to the other does not build everything again.
    store) scratch=".build/store"; app="${SPILLQUILL_APP:-build/store/SpillQuill.app}"; set -- --disable-default-traits ;;
    *) echo "SPILLQUILL_EDITION must be full or store" >&2; exit 1 ;;
esac
# Swift packages record the oldest supported macOS as the SDK, but macOS only gives Liquid Glass to apps
# that were built with the SDK of macOS 26 or later. So record the real one.
sdk="$(xcrun --sdk macosx --show-sdk-version)"
swift build -c release --product SpillQuillMac --scratch-path "$scratch" "$@" \
    -Xlinker -platform_version -Xlinker macos -Xlinker 15.0 -Xlinker "$sdk"
bin="$(swift build -c release --scratch-path "$scratch" "$@" --show-bin-path)"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/SpillQuillMac" "$app/Contents/MacOS/SpillQuill"
cp macos/Info.plist "$app/Contents/Info.plist"
cp macos/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
plutil -replace CFBundleShortVersionString -string "${SPILLQUILL_VERSION:-0.0.0-dev}" "$app/Contents/Info.plist"
plutil -replace CFBundleVersion -string "${SPILLQUILL_BUILD:-1}" "$app/Contents/Info.plist"
plist="$app/Contents/Info.plist"
licenses="$app/Contents/Resources/Licenses"
if [ "$edition" = store ]; then
    plutil -insert LSApplicationCategoryType -string public.app-category.productivity "$plist"
    plutil -insert CFBundleSupportedPlatforms -json '["MacOSX"]' "$plist"
    # The only encryption is the HTTPS of macOS, which needs no export documents.
    plutil -insert ITSAppUsesNonExemptEncryption -bool false "$plist"
    cp macos/PrivacyInfo.xcprivacy "$app/Contents/Resources/PrivacyInfo.xcprivacy"
fi
# The licenses of the code that is built into the app ask for this.
mkdir -p "$licenses/FluidAudio"
cp -R "$scratch/checkouts/FluidAudio/LICENSE" "$scratch/checkouts/FluidAudio/ThirdPartyLicenses" "$licenses/FluidAudio"
chmod -R u+w "$licenses"
local_identity="SpillQuill Local Signing"
security find-identity -p codesigning | grep -q "\"$local_identity\"" || local_identity="-"
identity="${SPILLQUILL_SIGN_IDENTITY:-$local_identity}"
entitlements="$(mktemp)"
trap 'rm -f "$entitlements" "$entitlements.profile"' EXIT
entitlements_source=macos/SpillQuill.entitlements
[ "$edition" = full ] || entitlements_source=macos/AppStore.entitlements
cp "$entitlements_source" "$entitlements"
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
if [ "$edition" = store ]; then
    # The store refuses files that are marked as downloaded, as the profile may be. The sandbox is always on, so that
    # a trial build has the same limits as the one from the store.
    xattr -cr "$app"
    codesign --force --sign "$identity" --options runtime --entitlements "$entitlements" "$app"
    codesign --verify --strict "$app"
    echo "Built $app"
    exit 0
fi
options="--timestamp --options runtime"
[ "$identity" != "-" ] || options=""
[ "$identity" = "-" ] || options="$options --entitlements $entitlements"
codesign --force --sign "$identity" $options "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
