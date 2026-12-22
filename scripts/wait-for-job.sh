#!/bin/bash
# Waits for another job of the same GitHub Actions run, and fails unless that job succeeded. For work that can start
# before the tests are done, but must not leave this machine until they have passed.
#   GH_TOKEN=... scripts/wait-for-job.sh test
# The token needs to read Actions. GitHub sets GITHUB_REPOSITORY and GITHUB_RUN_ID.
set -euo pipefail
job="${1:?Usage: scripts/wait-for-job.sh <job name>}"
: "${GH_TOKEN:?}" "${GITHUB_REPOSITORY:?}" "${GITHUB_RUN_ID:?}"

for _ in $(seq 90); do
    # An answer that does not come is asked for again. Only a clear success lets the caller go on.
    state="$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID/jobs?filter=latest&per_page=100" \
        | jq -r --arg job "$job" '.jobs[] | select(.name == $job) | "\(.status) \(.conclusion)"')" || state="unknown"
    case "$state" in
        "completed success") echo "The job \"$job\" passed"; exit 0 ;;
        completed*) echo "The job \"$job\" did not pass: ${state#completed }" >&2; exit 1 ;;
    esac
    echo "Waiting for the job \"$job\": ${state:-not found}"
    sleep 20
done
echo "The job \"$job\" was not done after half an hour" >&2
exit 1
