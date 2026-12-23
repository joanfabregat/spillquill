#!/bin/sh
# Runs the tests with Xcode, or with only the Command Line Tools installed.
#   SPILLQUILL_EDITION   full (default), or store for the Mac App Store edition
set -eu
cd "$(dirname "$0")/.."
plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
run() {
    if [ -d "$plugins" ]; then
        # The Command Line Tools do not add this folder to the plugin search path themselves.
        swift test -Xswiftc -plugin-path -Xswiftc "$plugins" "$@"
    else
        swift test "$@"
    fi
}
# Parakeet has tests of its own. They are left out when only some of the app's tests are asked for.
[ $# -gt 0 ] || run --package-path ParakeetCore
case "${SPILLQUILL_EDITION:-full}" in
    full) ;;
    # A folder of its own, so that going from one edition to the other does not build everything again.
    store) set -- --disable-default-traits --scratch-path .build/store "$@" ;;
    *) echo "SPILLQUILL_EDITION must be full or store" >&2; exit 1 ;;
esac
run "$@"
