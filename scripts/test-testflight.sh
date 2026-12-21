#!/bin/bash
# Runs scripts/testflight.sh against a stand-in for App Store Connect, which only knows the requests that Apple
# documents. Sends nothing anywhere.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
openssl ecparam -name prime256v1 -genkey -noout -out "$work/key.p8"

cat >"$work/bin/curl" <<'FAKE'
#!/bin/bash
# Answers like Apple, and writes down each request.
set -euo pipefail
method="" url="" data="" header=""
while (($#)); do
    case "$1" in
        -X) method="$2"; shift ;;
        --data) data="$2"; shift ;;
        --max-time) shift ;;
        -H) case "$2" in @*) header="$(cat "${2#@}")" ;; esac; shift ;;
        https://*) url="$1" ;;
    esac
    shift
done
request="$method ${url#https://api.appstoreconnect.apple.com/v1}"
echo "$request $data" >>"$FAKE_LOG"
refuse() { echo "{\"errors\":[{\"detail\":\"$1\"}]}"; echo "curl: (22) The requested URL returned error" >&2; exit 22; }
[[ "$header" =~ ^Authorization:\ Bearer\ [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]{86}$ ]] || refuse "Bad token"
[[ -z "$data" ]] || jq -e .data >/dev/null <<<"$data" || refuse "Bad JSON"
case "$request" in
    "GET /apps?filter%5BbundleId%5D="*) echo '{"data":[{"id":"app1"}]}' ;;
    "GET /builds?"*)
        # Missing at first, as after a real upload.
        if (($(grep -c '^GET /builds?' "$FAKE_LOG") < 2)); then echo '{"data":[]}'
        else echo '{"data":[{"id":"build1","attributes":{"processingState":"VALID"}}]}'; fi ;;
    "GET /builds/build1/betaBuildLocalizations") echo "$FAKE_LOCALIZATIONS" ;;
    "PATCH /betaBuildLocalizations/note1" | "POST /betaBuildLocalizations") echo '{"data":{}}' ;;
    "GET /betaGroups?filter%5Bapp%5D=app1&filter%5BisInternalGroup%5D=false&"*)
        [[ "$FAKE_GROUPS" != refused ]] || refuse "Groups are unavailable"
        echo "$FAKE_GROUPS" ;;
    "POST /betaGroups/group1/relationships/builds" | "POST /betaGroups/group2/relationships/builds") ;;
    "POST /betaAppReviewSubmissions")
        [[ "$FAKE_REVIEW" = accepted ]] || refuse "Another build is in review"
        echo '{"data":{}}' ;;
    *) refuse "Not a request that Apple accepts: $request" ;;
esac
FAKE
printf '#!/bin/sh\n' >"$work/bin/sleep"
# Only Macs have it, and the script only reads the bundle ID with it.
command -v plutil >/dev/null || printf '#!/bin/sh\necho com.example.app\n' >"$work/bin/plutil"
chmod +x "$work/bin/"*

# run: prints what the script prints, and returns its status.
run() {
    : >"$work/log"
    PATH="$work/bin:$PATH" FAKE_LOG="$work/log" FAKE_LOCALIZATIONS="$localizations" FAKE_GROUPS="$groups" \
        FAKE_REVIEW="$review" PLATFORM="${platform:-}" VERSION=0.1.0 BUILD=1 ASC_KEY="$work/key.p8" ASC_KEY_ID=key ASC_ISSUER_ID=issuer \
        scripts/testflight.sh 2>&1
}
fail() { printf '%s\n' "FAILED: $1" "--- output" "$output" "--- requests" "$(cat "$work/log")" >&2; exit 1; }
printed() { grep -qF -- "$1" <<<"$output" || fail "did not print: $1"; }
requested() { grep -qF -- "$1" "$work/log" || fail "did not request: $1"; }

two_groups='{"data":[{"id":"group1","attributes":{"name":"Public beta"}},{"id":"group2","attributes":{"name":"Friends"}}]}'

localizations='{"data":[{"id":"note1","attributes":{"locale":"en-US"}}]}' groups="$two_groups" review=accepted
output="$(run)" || fail "a normal release"
requested "PATCH /betaBuildLocalizations/note1"
requested "filter%5BpreReleaseVersion.platform%5D=MAC_OS"
requested "POST /betaGroups/group1/relationships/builds"
requested "POST /betaGroups/group2/relationships/builds"
printed "Added the build to Public beta"
printed "Sent the build to Beta App Review"

# The first build has no note yet, there may be no external group, and a refused review is only a warning.
localizations='{"data":[]}' groups='{"data":[]}' review=refused
output="$(run)" || fail "no groups, and a refused review"
requested "POST /betaBuildLocalizations"
printed "::warning::Beta App Review did not take build 1: Another build is in review"

# The iPhone, iPad and Watch build of the same version is a build of its own.
platform=IOS
output="$(run)" || fail "an iPhone build"
requested "filter%5BpreReleaseVersion.platform%5D=IOS"
printed "Build 0.1.0 (1) for IOS: VALID"
platform=

groups=refused
if output="$(run)"; then fail "refused groups must fail"; fi
printed "Groups are unavailable"

echo "scripts/testflight.sh works"
