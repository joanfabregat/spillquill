#!/bin/sh
# Runs the tests with Xcode, or with only the Command Line Tools installed.
set -eu
cd "$(dirname "$0")/.."
plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
if [ -d "$plugins" ]; then
    # The Command Line Tools do not add this folder to the plugin search path themselves.
    exec swift test -Xswiftc -plugin-path -Xswiftc "$plugins" "$@"
fi
exec swift test "$@"
