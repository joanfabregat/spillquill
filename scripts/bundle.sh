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
#   SPARKLE_PUBLIC_KEY                     the key that verifies updates. Without it, the app does not update itself.
#                                          Only for the full edition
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
    -Xlinker -platform_version -Xlinker macos -Xlinker 15.0 -Xlinker "$sdk" \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks
bin="$(swift build -c release --scratch-path "$scratch" "$@" --show-bin-path)"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/SpillQuillMac" "$app/Contents/MacOS/SpillQuill"
cp macos/Info.plist "$app/Contents/Info.plist"
cp macos/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# The icon with its light and dark versions, for macOS 26 and later. It is the same file as in the iPhone and iPad app.
# Only the full Xcode can build it. Without Xcode, the app keeps the light icon above.
if xcrun --find actool > /dev/null 2>&1; then
    xcrun actool ios/SpillQuill/App/AppIcon.icon --compile "$app/Contents/Resources" --platform macosx \
        --minimum-deployment-target 15.0 --app-icon AppIcon --output-partial-info-plist /dev/null > /dev/null
    [ -f "$app/Contents/Resources/Assets.car" ] || { echo "actool did not build the icon" >&2; exit 1; }
    plutil -insert CFBundleIconName -string AppIcon "$app/Contents/Info.plist"
    # actool also writes a smaller AppIcon.icns.
    cp macos/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
fi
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
else
    if [ -n "${SPARKLE_PUBLIC_KEY:-}" ]; then
        plutil -insert SUPublicEDKey -string "$SPARKLE_PUBLIC_KEY" "$plist"
        plutil -insert SUFeedURL -string https://joanfabregat.github.io/spillquill/appcast.xml "$plist"
        # The app decides when to look for updates. Installing without asking is allowed, but only the setting
        # "Install updates automatically" turns it on.
        plutil -insert SUEnableAutomaticChecks -bool false "$plist"
        plutil -insert SUAllowsAutomaticUpdates -bool true "$plist"
        plutil -insert SUAutomaticallyUpdate -bool false "$plist"
    fi
    # The app cannot start without Sparkle, with or without a key. The app is only for Apple silicon and has no
    # sandbox, so it needs no Intel code and no XPC services. The other folders are for building only.
    sparkle="$app/Contents/Frameworks/Sparkle.framework"
    mkdir -p "$app/Contents/Frameworks"
    ditto --arch arm64 "$bin/Sparkle.framework" "$sparkle"
    for part in XPCServices Headers PrivateHeaders Modules; do
        rm -rf "${sparkle:?}/$part" "${sparkle:?}/Versions/B/$part"
    done
    mkdir -p "$licenses/Sparkle"
    cp "$scratch/checkouts/Sparkle/LICENSE" "$licenses/Sparkle"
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
    # The iPhone app's keychain group, so that API keys can sync through iCloud Keychain. Without it, they stay
    # in the older keychain of this Mac.
    if allowed keychain-access-groups > /dev/null 2>&1; then
        /usr/libexec/PlistBuddy -c "Add :keychain-access-groups array" -c "Add :keychain-access-groups:0 string $id" \
            "$entitlements"
    else
        echo "No keychain group in the profile: API keys will not sync" >&2
    fi
    # install, not cp: the profile is written privately, and the store refuses files that only their owner can read.
    install -m 644 "$SPILLQUILL_PROFILE" "$app/Contents/embedded.provisionprofile"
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
