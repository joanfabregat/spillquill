#!/bin/sh
# Runs the tests with Xcode, or with only the Command Line Tools installed.
#   SPILLQUILL_EDITION   full (default), or store for the Mac App Store edition
set -eu
cd "$(dirname "$0")/.."
case "${SPILLQUILL_EDITION:-full}" in
    full) ;;
    # A folder of its own, so that going from one edition to the other does not build everything again.
    store) set -- --disable-default-traits --scratch-path .build/store "$@" ;;
    *) echo "SPILLQUILL_EDITION must be full or store" >&2; exit 1 ;;
esac
plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [ -d "$plugins" ]; then
    # The Command Line Tools do not add this folder to the plugin search path themselves.
    exec swift test -Xswiftc -plugin-path -Xswiftc "$plugins" "$@"
fi
exec swift test "$@"
