#!/bin/bash
# Builds the iPhone and iPad app, with its keyboard and its Apple Watch app inside, for the App Store:
#   scripts/package-ios.sh 0.1.0-beta.2
# writes build/ios/SpillQuill.ipa, ready for TestFlight. The version loses its "-beta.2": Apple wants plain numbers.
# Environment:
#   SPILLQUILL_BUILD           the build number, 1 by default.
#   SPILLQUILL_IOS_PROFILES    a folder with the three App Store profiles: app.mobileprovision,
#                              keyboard.mobileprovision and watch.mobileprovision. Without it, the app is built
#                              unsigned, which only checks that it builds.
#   SPILLQUILL_SIGN_IDENTITY   the Apple Distribution certificate's name, in a keychain the build can use.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?Give the version, such as 0.1.0-beta.2}"
VERSION="${VERSION%%-*}"
BUILD="${SPILLQUILL_BUILD:-1}"
PROJECT=ios/SpillQuill/SpillQuill.xcodeproj
OUT=build/ios
BASE_ID=com.joanfabregat.spillquill
rm -rf "$OUT"
mkdir -p "$OUT"
archive=(xcodebuild archive -project "$PROJECT" -scheme SpillQuill -configuration Release
    -destination generic/platform=iOS -archivePath "$OUT/SpillQuill.xcarchive"
    MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD")

if [[ -z "${SPILLQUILL_IOS_PROFILES:-}" ]]; then
    "${archive[@]}" CODE_SIGNING_ALLOWED=NO -quiet
    echo "Built $VERSION ($BUILD) unsigned, in $OUT. Set SPILLQUILL_IOS_PROFILES to sign it."
    exit 0
fi
: "${SPILLQUILL_SIGN_IDENTITY:?Set it to the Apple Distribution certificate}"

# Each target signs with its own profile. Xcode keeps profiles by UUID in its own folder.
installed="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$installed"
profiles="" team=""
for pair in "app:$BASE_ID:SpillQuill" "keyboard:$BASE_ID.keyboard:Keyboard" \
    "watch:$BASE_ID.watchkitapp:SpillQuillWatch"; do
    IFS=: read -r file bundle target <<<"$pair"
    profile="$SPILLQUILL_IOS_PROFILES/$file.mobileprovision"
    [[ -f "$profile" ]] || { echo "Missing $profile" >&2; exit 1; }
    plist="$(security cms -D -i "$profile")"
    uuid="$(plutil -extract UUID raw - <<<"$plist")"
    team="$(plutil -extract TeamIdentifier.0 raw - <<<"$plist")"
    id="$(plutil -extract Entitlements.application-identifier raw - <<<"$plist")"
    [[ "$id" == "$team.$bundle" ]] || { echo "$file.mobileprovision is for $id, not $bundle" >&2; exit 1; }
    cp "$profile" "$installed/$uuid.mobileprovision"
    echo "SPILLQUILL_PROFILE_$target = $uuid" >>"$OUT/signing.xcconfig"
    profiles+="<key>$bundle</key><string>$uuid</string>"
done
cat >>"$OUT/signing.xcconfig" <<EOF
CODE_SIGN_STYLE = Manual
CODE_SIGN_IDENTITY = $SPILLQUILL_SIGN_IDENTITY
DEVELOPMENT_TEAM = $team
PROVISIONING_PROFILE_SPECIFIER = \$(SPILLQUILL_PROFILE_\$(TARGET_NAME))
EOF

"${archive[@]}" -xcconfig "$OUT/signing.xcconfig" -quiet

cat >"$OUT/export.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>method</key><string>app-store-connect</string>
    <key>signingStyle</key><string>manual</string>
    <key>signingCertificate</key><string>$SPILLQUILL_SIGN_IDENTITY</string>
    <key>teamID</key><string>$team</string>
    <key>provisioningProfiles</key><dict>$profiles</dict>
    <key>manageAppVersionAndBuildNumber</key><false/>
    <key>uploadSymbols</key><true/>
</dict></plist>
EOF
xcodebuild -exportArchive -archivePath "$OUT/SpillQuill.xcarchive" -exportPath "$OUT" \
    -exportOptionsPlist "$OUT/export.plist" -quiet
# The signing files hold the team ID: they stay on this machine.
rm "$OUT/signing.xcconfig" "$OUT/export.plist"
[[ -f "$OUT/SpillQuill.ipa" ]] || { echo "The export made no SpillQuill.ipa" >&2; exit 1; }
echo "Built $OUT/SpillQuill.ipa, version $VERSION ($BUILD)"
