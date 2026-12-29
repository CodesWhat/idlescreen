#!/bin/bash
# GitHub often has no arm64 Mac for CI Verify's macos-verify job and cancels it
# with no steps and no runner, which fails build-and-test. Rerun the failed jobs
# once for exactly that case. Env: GH_REPO, RUN_ID, RUN_ATTEMPT.
set -euo pipefail

: "${GH_REPO:?}" "${RUN_ID:?}" "${RUN_ATTEMPT:?}"
[[ "$RUN_ID" =~ ^[0-9]+$ ]] || { echo "RUN_ID must be digits" >&2; exit 1; }
[[ "$RUN_ATTEMPT" =~ ^[0-9]+$ ]] || { echo "RUN_ATTEMPT must be digits" >&2; exit 1; }

if [[ "$RUN_ATTEMPT" != 1 ]]; then
  echo "skip: run attempt is $RUN_ATTEMPT, only attempt 1 is rerun"
  exit 0
fi

jobs="$(gh api --paginate "repos/$GH_REPO/actions/runs/$RUN_ID/attempts/1/jobs?per_page=100")"

# Prints why the run must be left alone, or nothing when it should be rerun.
reason="$(jq -rs '
  if length == 0 or any(.[]; (.jobs? | type) != "array") then "unexpected jobs response"
  else
    [.[].jobs[]] as $jobs
    | [$jobs[] | select(.name? == "macos-verify")] as $mac
    | if ($mac | length) != 1 then "expected one macos-verify job, found \($mac | length)"
      elif $mac[0].conclusion != "cancelled" then "macos-verify was not cancelled"
      elif $mac[0].steps != [] then "macos-verify has steps or no step list"
      elif ($mac[0] | has("runner_name") and (.runner_name == null or .runner_name == "") | not)
      then "macos-verify has a runner or no runner field"
      else
        first(
          $jobs[]
          | select(.name != "macos-verify")
          | select(
              (.name | type) != "string" or
              ((.conclusion == "success" or .conclusion == "skipped" or
                (.conclusion == "failure" and (.name == "build-and-test" or .name == "receipt"))) | not))
          | "job \(.name) ended as \(.conclusion)"
        ) // ""
      end
  end
' <<<"$jobs")"

if [[ -n "$reason" ]]; then
  echo "skip: $reason"
  exit 0
fi

echo "macos-verify never got a runner, rerunning the failed jobs of run $RUN_ID"
gh api -X POST "repos/$GH_REPO/actions/runs/$RUN_ID/rerun-failed-jobs"
