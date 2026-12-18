#!/bin/sh
# Builds the download's disk image from an unsigned app and opens it, to look at its window.
#   scripts/dmg-preview.sh                    builds the app first
#   scripts/dmg-preview.sh path/to/SpillQuill.app
#   SPILLQUILL_SAVE_LAYOUT=1 scripts/dmg-preview.sh
#                                             also saves Finder's layout as macos/dmg/DS_Store, which the release
#                                             uses if Finder cannot lay out the window on GitHub's Mac
# The first time, macOS asks whether the terminal may control Finder: allow it, or the window keeps a plain layout.
set -eu
cd "$(dirname "$0")/.."
if [ -n "${1:-}" ]; then export SPILLQUILL_PREBUILT_APP="$1"; fi
SPILLQUILL_SIGN_IDENTITY=- SPILLQUILL_DMG_LAYOUT=finder scripts/package.sh 0.0.0-preview
open build/release/SpillQuill-0.0.0-preview.dmg
