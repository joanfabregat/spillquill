#!/bin/bash
# Checks that a packaged app starts and keeps running, which it does not if a framework is missing. For GitHub's Macs:
# on your own, a SpillQuill that is already open makes the new one quit.
#   scripts/test-launch.sh build/store/SpillQuill.app
set -euo pipefail
app="${1:?Usage: scripts/test-launch.sh <app>}"
"$app/Contents/MacOS/SpillQuill" &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
for _ in $(seq 10); do
    sleep 1
    if ! kill -0 "$pid" 2>/dev/null; then
        status=0
        wait "$pid" || status=$?
        echo "$app stopped by itself with status $status" >&2
        exit 1
    fi
done
echo "$app starts"
