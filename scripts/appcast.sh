#!/bin/sh
# Writes build/appcast/appcast.xml, the list of versions that installed copies read to find updates.
# Run scripts/package.sh with SPARKLE_PUBLIC_KEY first.
#   SPARKLE_PRIVATE_KEY=... scripts/appcast.sh 0.1.0-beta.1 notes.md
#   SPILLQUILL_IMAGE      the download to announce (default: the .dmg from scripts/package.sh)
#   SPILLQUILL_FEED_URL   the list to continue from (default: the published one)
#   SPILLQUILL_APPCAST    the file to write (default: as above)
#
# The list has the newest stable version and the newest beta. Betas are in a channel of their own, which only
# people who already use a beta follow. A stable version is for everyone.
set -eu
cd "$(dirname "$0")/.."
version="${1:?Usage: scripts/appcast.sh <version> <release notes file>}"
notes="${2:?Usage: scripts/appcast.sh <version> <release notes file>}"
: "${SPARKLE_PRIVATE_KEY:?}"
image="${SPILLQUILL_IMAGE:-build/release/SpillQuill-$version.dmg}"
feed="${SPILLQUILL_FEED_URL:-https://joanfabregat.github.io/spillquill/appcast.xml}"
appcast="${SPILLQUILL_APPCAST:-build/appcast/appcast.xml}"
repository="https://github.com/joanfabregat/spillquill"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

mkdir "$work/versions"
# Sparkle's tool finds the notes by their name, and puts them in the list as Markdown.
cp "$image" "$work/versions/SpillQuill-$version.${image##*.}"
cp "$notes" "$work/versions/SpillQuill-$version.md"

# Only a missing list means that this is the first one. After any other problem, versions would get lost.
status="$(curl --silent --show-error --location --output "$work/versions/appcast.xml" --write-out '%{http_code}' "$feed")"
case "$status" in
    # Without a connection, curl itself fails. 000 is a local file, as in the tests.
    200 | 000) ;;
    404) rm "$work/versions/appcast.xml"; echo "There is no list yet, so this starts one." ;;
    *) echo "Could not read $feed: status $status" >&2; exit 1 ;;
esac

set --
case "$version" in *-beta.*) set -- --channel beta ;; esac
# The key goes through standard input, because other programs can see command lines. The home folder is for the
# tool's cache.
printf '%s\n' "$SPARKLE_PRIVATE_KEY" | env -u SPARKLE_PRIVATE_KEY CFFIXED_USER_HOME="$work" \
    .build/artifacts/sparkle/Sparkle/bin/generate_appcast --ed-key-file - \
    --download-url-prefix "$repository/releases/download/v$version/" --link "$repository" \
    --full-release-notes-url "$repository/releases" --embed-release-notes \
    --maximum-versions 1 --maximum-deltas 0 "$@" "$work/versions"

# The tool only warns when the private key does not belong to the public key in the app.
unsigned="$(xmllint --xpath 'count(//enclosure[not(@*[local-name() = "edSignature"])])' "$work/versions/appcast.xml")"
[ "$unsigned" = 0 ] || { echo "The private key does not match the app's public key" >&2; exit 1; }
mkdir -p "$(dirname "$appcast")"
cp "$work/versions/appcast.xml" "$appcast"
echo "Wrote $appcast"
