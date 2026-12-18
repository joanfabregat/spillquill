#!/bin/sh
# Builds build/store/SpillQuill-<version>.pkg, to upload to App Store Connect.
#   scripts/package-store.sh 0.1.0-beta.2
# The App Store takes plain versions: a beta of 0.1.0 is 0.1.0 there, told apart from the others by its build.
#   SPILLQUILL_SIGN_IDENTITY        an "Apple Distribution" certificate, or - for a trial run (default: -)
#   SPILLQUILL_INSTALLER_IDENTITY   a "3rd Party Mac Developer Installer" or "Mac Installer Distribution" certificate
#   SPILLQUILL_PROFILE              the Mac App Store provisioning profile (.provisionprofile)
#   SPILLQUILL_BUILD                the build number, higher than in any earlier upload
set -eu
# The store refuses a package with files that only their owner can read.
umask 022
cd "$(dirname "$0")/.."
version="${1:?Usage: scripts/package-store.sh <version>}"
if ! printf '%s' "$version" | grep -Eqx '[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?'; then
    echo "Not a version: $version" >&2
    exit 1
fi
version="${version%%-*}"
identity="${SPILLQUILL_SIGN_IDENTITY:--}"
if [ "$identity" != "-" ]; then
    installer="${SPILLQUILL_INSTALLER_IDENTITY:?Set it to the installer certificate}"
    : "${SPILLQUILL_PROFILE:?Set it to the provisioning profile}"
    : "${SPILLQUILL_BUILD:?Set it to a build number}"
fi
out="build/store"
app="$out/SpillQuill.app"
package="$out/SpillQuill-$version.pkg"
rm -rf "$out"
mkdir -p "$out"

SPILLQUILL_EDITION=store SPILLQUILL_VERSION="$version" SPILLQUILL_SIGN_IDENTITY="$identity" SPILLQUILL_APP="$app" \
    scripts/bundle.sh
if [ "$identity" = "-" ]; then
    productbuild --component "$app" /Applications "$package"
    echo "Built $package for a trial run: the store does not accept it."
else
    productbuild --sign "$installer" --component "$app" /Applications "$package"
    echo "Built $package: signed for the store."
fi
