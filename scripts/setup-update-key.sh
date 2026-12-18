#!/bin/sh
# Creates the key that signs updates, and gives it to GitHub. Run once, in Terminal, from the repository folder:
#   scripts/setup-update-key.sh
# The private part goes into your login Keychain and to GitHub. It is never printed. At the end a Finder window
# shows a copy of it, in case you want a backup. The copy is deleted after. A backup is optional: see docs/RELEASING.md.
set -eu

repo="joanfabregat/spillquill"
cd "$(dirname "$0")/.."

echo "1/4 Fetching Sparkle's key tool…"
swift package resolve >/dev/null
keys=.build/artifacts/sparkle/Sparkle/bin/generate_keys
[ -x "$keys" ] || { echo "Cannot find $keys." >&2; exit 1; }

echo "2/4 Creating the key. macOS may ask for your Keychain password."
if "$keys" --account spillquill -p >/dev/null 2>&1; then
    echo "    A key already exists in your Keychain, so it is kept."
else
    "$keys" --account spillquill >/dev/null
fi

echo "3/4 Giving both parts to GitHub…"
gh variable set SPARKLE_PUBLIC_KEY --env release --repo "$repo" --body "$("$keys" --account spillquill -p)"
folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
"$keys" --account spillquill -x "$folder/spillquill-updates.key"
gh secret set SPARKLE_PRIVATE_KEY --env release --repo "$repo" < "$folder/spillquill-updates.key"

echo "4/4 If you want a backup, add spillquill-updates.key from the Finder window to your password manager."
open "$folder"
printf "    Press Return to delete the copy. "
read -r _
echo "Done. GitHub has the key, and your Keychain keeps it too."
