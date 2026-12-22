#!/bin/bash
# Gives an uploaded build to the external TestFlight groups, such as the public beta, once Apple has processed it:
# it waits for the build, sets its "What to Test" note, adds it to every external group and sends it to Beta App
# Review. The internal group gets each build by itself. Nothing is ever submitted for App Store review here.
#   VERSION=0.1.0 BUILD=97 scripts/testflight.sh
#   VERSION=0.1.0 BUILD=97 scripts/testflight.sh --uploaded   Succeeds only if Apple already has the build.
# Environment:
#   ASC_KEY, ASC_KEY_ID, ASC_ISSUER_ID   App Store Connect API key (a file path and two IDs).
#   PLATFORM                              MAC_OS by default, or IOS for the iPhone, iPad and Watch app.
#   WHAT_TO_TEST                          The note's file, macos/WhatToTest.txt by default.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${VERSION:?}" "${BUILD:?}" "${ASC_KEY:?}" "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}"
# Not with plutil, because this also runs on Linux.
BUNDLE_ID="$(sed -n 's:.*<key>CFBundleIdentifier</key><string>\([^<]*\)</string>.*:\1:p' macos/Info.plist)"
[[ -n "$BUNDLE_ID" ]] || { echo "No bundle ID in macos/Info.plist" >&2; exit 1; }
API=https://api.appstoreconnect.apple.com/v1
PLATFORM="${PLATFORM:-MAC_OS}"
WHAT_TO_TEST="${WHAT_TO_TEST:-macos/WhatToTest.txt}"

b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }

# A short-lived token, signed with the API key. openssl writes the signature in ASN.1, where a JWT wants r and s
# as two 32-byte numbers side by side.
token() {
    local now header payload r s
    now="$(date +%s)"
    header="$(printf '{"alg":"ES256","kid":"%s","typ":"JWT"}' "$ASC_KEY_ID" | b64url)"
    payload="$(printf '{"iss":"%s","iat":%d,"exp":%d,"aud":"appstoreconnect-v1"}' \
        "$ASC_ISSUER_ID" "$now" $((now + 1200)) | b64url)"
    read -r r s < <(printf '%s' "$header.$payload" | openssl dgst -sha256 -sign "$ASC_KEY" \
        | openssl asn1parse -inform DER | awk -F: '/INTEGER/ { print $NF }' | tr '\n' ' ')
    r="$(printf '%064s' "$r" | tr ' ' 0)" s="$(printf '%064s' "$s" | tr ' ' 0)"
    printf '%s.%s' "$header.$payload" "$(printf '%s%s' "${r: -64}" "${s: -64}" | xxd -r -p | b64url)"
}

# api METHOD PATH [JSON]: prints the response, and fails on an error status after printing Apple's explanation.
# The token goes through a file descriptor, so that it never shows in the process list.
api() {
    local args=(--silent --show-error --fail-with-body --max-time 60 -X "$1")
    [[ -z "${3:-}" ]] || args+=(-H 'Content-Type: application/json' --data "$3")
    curl "${args[@]}" -H @<(printf 'Authorization: Bearer %s\n' "$(token)") "$API$2"
}

APP_ID="$(api GET "/apps?filter%5BbundleId%5D=$BUNDLE_ID&fields%5Bapps%5D=name" | jq -r '.data[0].id // empty')"
[[ -n "$APP_ID" ]] || { echo "No app with the bundle ID $BUNDLE_ID in App Store Connect" >&2; exit 1; }

# --uploaded only answers whether Apple already has this build, so that a second run skips the upload.
if [[ "${1:-}" == --uploaded ]]; then
    found="$(api GET "/builds?filter%5Bapp%5D=$APP_ID&filter%5Bversion%5D=$BUILD&filter%5BpreReleaseVersion.version%5D=$VERSION&filter%5BpreReleaseVersion.platform%5D=$PLATFORM&fields%5Bbuilds%5D=processingState")"
    [[ "$(jq '.data | length' <<<"$found")" -gt 0 ]]
    exit
fi

# Apple processes an upload for a few minutes before it can be tested.
build=""
for _ in $(seq 120); do
    found="$(api GET "/builds?filter%5Bapp%5D=$APP_ID&filter%5Bversion%5D=$BUILD&filter%5BpreReleaseVersion.version%5D=$VERSION&filter%5BpreReleaseVersion.platform%5D=$PLATFORM&fields%5Bbuilds%5D=processingState")"
    state="$(jq -r '.data[0].attributes.processingState // "MISSING"' <<<"$found")"
    echo "Build $VERSION ($BUILD) for $PLATFORM: $state"
    case "$state" in
        VALID) build="$(jq -r '.data[0].id' <<<"$found")"; break ;;
        FAILED | INVALID) echo "Apple could not process the build" >&2; exit 1 ;;
    esac
    sleep 30
done
[[ -n "$build" ]] || { echo "The build was not ready after an hour" >&2; exit 1; }

note="$(cat "$WHAT_TO_TEST")"
localization="$(api GET "/builds/$build/betaBuildLocalizations" | jq -r '.data[] | select(.attributes.locale == "en-US") | .id')"
if [[ -n "$localization" ]]; then
    api PATCH "/betaBuildLocalizations/$localization" "$(jq -n --arg id "$localization" --arg note "$note" \
        '{data: {type: "betaBuildLocalizations", id: $id, attributes: {whatsNew: $note}}}')" >/dev/null
else
    api POST /betaBuildLocalizations "$(jq -n --arg build "$build" --arg note "$note" \
        '{data: {type: "betaBuildLocalizations", attributes: {locale: "en-US", whatsNew: $note},
          relationships: {build: {data: {type: "builds", id: $build}}}}}')" >/dev/null
fi
echo "Set the What to Test note"

# Not /apps/<id>/betaGroups, which accepts no filters.
groups="$(api GET "/betaGroups?filter%5Bapp%5D=$APP_ID&filter%5BisInternalGroup%5D=false&fields%5BbetaGroups%5D=name&limit=200")" \
    || { echo "Could not list the TestFlight groups: $groups" >&2; exit 1; }
# Apple can refuse a build with a 404 for a little while after processing it, so each group is tried again.
jq -r '.data[] | "\(.id) \(.attributes.name)"' <<<"$groups" | while read -r group name; do
    for try in $(seq 10); do
        if response="$(api POST "/betaGroups/$group/relationships/builds" \
            "$(jq -n --arg build "$build" '{data: [{type: "builds", id: $build}]}')" 2>&1)"; then
            echo "Added the build to $name"
            break
        fi
        [[ $try -lt 10 ]] || { echo "Could not add the build to $name: $response" >&2; exit 1; }
        echo "Could not add the build to $name yet, trying again: $response"
        sleep 30
    done
done

# Apple reviews one build of a version at a time, and usually lets later builds of the same version through at
# once. An older build of this version still waiting for review would block this one, perhaps for days, and the
# API cannot withdraw a review. Expiring that build withdraws it, as fastlane's reject_build_waiting_for_review
# does. Its testers get this build instead.
older="$(api GET "/builds?filter%5Bapp%5D=$APP_ID&filter%5BpreReleaseVersion.version%5D=$VERSION&filter%5BpreReleaseVersion.platform%5D=$PLATFORM&filter%5Bexpired%5D=false&filter%5BbetaAppReviewSubmission.betaReviewState%5D=WAITING_FOR_REVIEW,IN_REVIEW&fields%5Bbuilds%5D=version&limit=50")" \
    || { echo "::warning::Could not list the builds waiting for review: $older"; older='{"data":[]}'; }
# Only builds older than this one, so that a run for an older tag never withdraws a newer build.
jq -r --arg build "$build" --argjson number "$BUILD" \
    '.data[] | select(.id != $build and (.attributes.version | tonumber? // empty) < $number) | "\(.id) \(.attributes.version)"' \
    <<<"$older" | while read -r id number; do
    if api PATCH "/builds/$id" "$(jq -n --arg id "$id" \
        '{data: {type: "builds", id: $id, attributes: {expired: true}}}')" >/dev/null; then
        echo "Expired build $number, which was waiting for Beta App Review, to submit build $BUILD instead"
    else
        echo "::warning::Could not expire build $number, which waits for Beta App Review"
    fi
done

# A refusal here leaves the build in its groups, waiting to be submitted by hand, so it only warns.
if result="$(api POST /betaAppReviewSubmissions "$(jq -n --arg build "$build" \
    '{data: {type: "betaAppReviewSubmissions", relationships: {build: {data: {type: "builds", id: $build}}}}}')" 2>/dev/null)"; then
    echo "Sent the build to Beta App Review"
else
    reason="$(jq -r '[.errors[]?.detail] | join(" ")' <<<"$result" 2>/dev/null || true)"
    echo "::warning::Beta App Review did not take build $BUILD: ${reason:-$result}"
fi
