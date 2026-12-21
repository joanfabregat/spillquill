#!/bin/sh
# Builds build/release/SpillQuill-<version>.dmg, ready to download: a small window with the app on the left, an arrow,
# and the Applications folder on the right, to drag the app across.
#   scripts/package.sh 0.1.0-beta.1
#   SPILLQUILL_SIGN_IDENTITY   a "Developer ID Application" certificate, or - for a trial run (default: -)
#   NOTARY_KEY_FILE, NOTARY_KEY_ID, NOTARY_ISSUER_ID
#                              App Store Connect API key. Without it, the image is not notarized, and macOS
#                              warns whoever downloads it.
#   SPILLQUILL_PREBUILT_APP    an app to put in the image instead of building one, for scripts/dmg-preview.sh
#   SPILLQUILL_DMG_LAYOUT      finder: Finder lays out the window, which needs a logged-in Mac
#                              stored: use macos/dmg/DS_Store, saved from an earlier Finder layout
#                              plain: no layout, for the tests
#                              auto (default): finder, else stored, else plain
#   SPILLQUILL_SAVE_LAYOUT     1 saves Finder's layout as macos/dmg/DS_Store, for Macs where Finder cannot do it
set -eu
# The image must stay readable for everyone, whatever the caller's umask.
umask 022
cd "$(dirname "$0")/.."
version="${1:?Usage: scripts/package.sh <version>}"
identity="${SPILLQUILL_SIGN_IDENTITY:--}"
layout="${SPILLQUILL_DMG_LAYOUT:-auto}"
out="build/release"
image="$out/SpillQuill-$version.dmg"
# Must match scripts/dmg-background.swift.
width=540 height=380
volume="SpillQuill"
rm -rf "$out"
mkdir -p "$out/image/.background"
work="$(mktemp -d)"
mount=""
trap '[ -z "$mount" ] || hdiutil detach -quiet -force "$mount" 2>/dev/null || true; rm -rf "$work"' EXIT

if [ -n "${SPILLQUILL_PREBUILT_APP:-}" ]; then
    ditto "$SPILLQUILL_PREBUILT_APP" "$out/image/SpillQuill.app"
else
    SPILLQUILL_VERSION="$version" SPILLQUILL_SIGN_IDENTITY="$identity" SPILLQUILL_APP="$out/image/SpillQuill.app" \
        scripts/bundle.sh
fi
ln -s /Applications "$out/image/Applications"
# One file with both sizes, so that the background is sharp on any screen.
tiffutil -cathidpicheck macos/dmg/background.png macos/dmg/background@2x.png \
    -out "$out/image/.background/background.tiff" > /dev/null

# disk_image <hdiutil arguments>: tries again for a while, because macOS is sometimes busy with the disk, for example
# when Spotlight or Finder reads it. Says what went wrong each time, and leaves hdiutil's answer in $said.
disk_image() {
    tries=1
    until said="$(hdiutil "$@" 2>&1)"; do
        echo "hdiutil $1 failed, try $tries of 10: $said" >&2
        [ "$tries" -lt 10 ] || return 1
        tries=$((tries + 1))
        sleep 3
    done
}

# Writable first, so that the window can be laid out, with room for Finder's notes.
megabytes=$(($(du -sm "$out/image" | cut -f1) + 20))
disk_image create -ov -volname "$volume" -srcfolder "$out/image" -fs HFS+ -format UDRW -size "${megabytes}m" \
    "$work/rw.dmg"
# Under /Volumes, where Finder sees it. It may be "SpillQuill 1" if another SpillQuill disk is open.
disk_image attach -readwrite -noverify -noautoopen "$work/rw.dmg"
mount="$(printf '%s\n' "$said" | awk -F "\t" '/\/Volumes\// { print $NF }')"
[ -d "$mount" ] || { echo "Could not mount the disk image" >&2; exit 1; }

# Finder finds the disk by the name it was mounted under.
finder_layout() {
    osascript - "$(basename "$mount")" "$width" "$height" <<'EOF'
on run {volumeName, w, h}
    set w to w as integer
    set h to h as integer
    tell application "Finder"
        tell disk volumeName
            open
            set current view of container window to icon view
            set toolbar visible of container window to false
            set statusbar visible of container window to false
            -- The title bar is not part of the picture.
            set the bounds of container window to {200, 120, 200 + w, 120 + h + 28}
            set options to the icon view options of container window
            set arrangement of options to not arranged
            set icon size of options to 128
            set text size of options to 13
            set background picture of options to file ".background:background.tiff"
            set position of item "SpillQuill.app" of container window to {140, 170}
            set position of item "Applications" of container window to {400, 170}
            update without registering applications
            delay 1
            close
        end tell
    end tell
end run
EOF
    # Finder writes its notes a moment later.
    sleep 2
}

stored_layout() {
    [ -f macos/dmg/DS_Store ] || return 1
    cp macos/dmg/DS_Store "$mount/.DS_Store"
}

case "$layout" in
    finder) finder_layout ;;
    stored) stored_layout ;;
    plain) ;;
    auto)
        if ! finder_layout 2>/dev/null; then
            if stored_layout; then
                echo "Finder could not lay out the window here, so the stored layout is used."
            else
                echo "Finder could not lay out the window here, and no layout is stored: the window is plain." >&2
            fi
        fi
        ;;
    *) echo "SPILLQUILL_DMG_LAYOUT must be finder, stored, plain or auto" >&2; exit 1 ;;
esac
if [ "${SPILLQUILL_SAVE_LAYOUT:-}" = 1 ]; then
    cp "$mount/.DS_Store" macos/dmg/DS_Store
    echo "Saved the layout as macos/dmg/DS_Store"
fi
rm -rf "$mount/.fseventsd" "$mount/.Trashes"
disk_image detach "$mount"
disk_image convert "$work/rw.dmg" -ov -format UDZO -imagekey zlib-level=9 -o "$image"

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
