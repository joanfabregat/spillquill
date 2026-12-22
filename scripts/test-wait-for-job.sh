#!/bin/bash
# Runs scripts/wait-for-job.sh against a stand-in for GitHub: it must only succeed when the job did.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"
# Gives the answers in $work/answers one after the other, and then the last one again and again.
cat >"$work/bin/gh" <<'FAKE'
#!/bin/bash
set -euo pipefail
answer="$(head -1 "$FAKE_ANSWERS")"
if (($(wc -l <"$FAKE_ANSWERS") > 1)); then
    tail -n +2 "$FAKE_ANSWERS" >"$FAKE_ANSWERS.rest"
    mv "$FAKE_ANSWERS.rest" "$FAKE_ANSWERS"
fi
[[ "$answer" != unreachable ]] || { echo "HTTP 502" >&2; exit 1; }
echo "$answer"
FAKE
printf '#!/bin/sh\n' >"$work/bin/sleep"
chmod +x "$work/bin/"*

# job STATUS CONCLUSION: GitHub's answer, with another job that passed.
job() {
    printf '{"jobs":[{"name":"other","status":"completed","conclusion":"success"},{"name":"test","status":"%s","conclusion":%s}]}\n' "$1" "$2"
}
# expect STATUS NAME ANSWER...
expect() {
    local expected="$1" name="$2" status=0
    shift 2
    printf '%s\n' "$@" >"$work/answers"
    output="$(PATH="$work/bin:$PATH" FAKE_ANSWERS="$work/answers" GH_TOKEN=token GITHUB_REPOSITORY=me/app \
        GITHUB_RUN_ID=1 scripts/wait-for-job.sh test 2>&1)" || status=$?
    [[ $status = "$expected" ]] || { printf '%s\n' "FAILED: $name: status $status" "$output" >&2; exit 1; }
}
expect 0 "a job that passes" "$(job queued null)" unreachable "$(job in_progress null)" "$(job completed '"success"')"
expect 1 "a job that fails" "$(job in_progress null)" "$(job completed '"failure"')"
expect 1 "a cancelled job" "$(job completed '"cancelled"')"
expect 1 "a skipped job" "$(job completed '"skipped"')"
expect 1 "a job that does not exist" '{"jobs":[{"name":"other","status":"completed","conclusion":"success"}]}'
expect 1 "GitHub out of reach" unreachable
echo "scripts/wait-for-job.sh works"
