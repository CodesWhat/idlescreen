#!/bin/bash
# Covers rerun-unassigned-mac.sh with a stub gh serving canned job lists,
# including multi-page --paginate output (concatenated objects).
set -euo pipefail

script_root="$(cd "$(dirname "$0")" && pwd)"
scratch_root="$(mktemp -d /tmp/idlescreen-rerun-mac.XXXXXX)"
trap '/bin/rm -rf "${scratch_root:?}"' EXIT

mkdir "$scratch_root/bin"
cat >"$scratch_root/bin/gh" <<'STUB'
#!/bin/bash
# Logs every call. Serves $STUB_DIR/jobs.json; fetch.fail and post.fail force errors.
echo "$*" >>"$STUB_DIR/calls"
case "$*" in
  "api --paginate repos/Example/repo/actions/runs/42/attempts/1/jobs?per_page=100")
    [[ ! -f "$STUB_DIR/fetch.fail" ]] || exit 1
    cat "$STUB_DIR/jobs.json"
    ;;
  "api -X POST repos/Example/repo/actions/runs/42/rerun-failed-jobs")
    [[ ! -f "$STUB_DIR/post.fail" ]] || exit 1
    ;;
  *) echo "unexpected call: $*" >&2; exit 1 ;;
esac
STUB
chmod +x "$scratch_root/bin/gh"

fail() { echo "FAIL: $*" >&2; exit 1; }
case_dir=""
post="api -X POST repos/Example/repo/actions/runs/42/rerun-failed-jobs"

job() { # name conclusion [runner_name] [step_count]
  jq -cn --arg name "$1" --arg conclusion "$2" --arg runner "${3-GitHub Actions 1}" --argjson steps "${4-6}" \
    '{name: $name, status: "completed", conclusion: $conclusion, runner_name: $runner, steps: [range($steps) | {number: .}]}'
}

page() { jq -cs '{total_count: length, jobs: .}'; }

# The job list of a PR run that lost its Mac.
lost_mac_jobs() {
  local name
  for name in changes script-checks receipt-check qlty website; do job "$name" success; done
  job macos-verify cancelled "" 0
  job build-and-test failure
  echo '{"name":"coverage","conclusion":"skipped","runner_name":null,"steps":[]}'
  echo '{"name":"receipt","conclusion":"skipped","runner_name":null,"steps":[]}'
}

new_case() {
  case_dir="$(mktemp -d "$scratch_root/case.XXXXXX")"
  : >"$case_dir/calls"
  lost_mac_jobs | page >"$case_dir/jobs.json"
}

# Replaces the named job in the fixture.
replace() { # name replacement_json
  jq -c --arg name "$1" --argjson new "$2" '.jobs |= map(if .name == $name then $new else . end)' \
    "$case_dir/jobs.json" >"$case_dir/jobs.tmp"
  mv "$case_dir/jobs.tmp" "$case_dir/jobs.json"
}

run_script() { # attempt
  local got=0
  STUB_DIR="$case_dir" PATH="$scratch_root/bin:$PATH" GH_REPO=Example/repo RUN_ID=42 RUN_ATTEMPT="$1" \
    "$script_root/rerun-unassigned-mac.sh" >"$case_dir/out" 2>"$case_dir/err" || got=$?
  echo "$got"
}

posts() { grep -c -- '-X POST' "$case_dir/calls" || true; }

expect_rerun() {
  local got
  got="$(run_script 1)"
  [[ "$got" -eq 0 ]] || fail "$1: expected exit 0, got $got ($(cat "$case_dir/err"))"
  [[ "$(posts)" -eq 1 ]] && grep -Fxq -- "$post" "$case_dir/calls" || fail "$1: expected one rerun POST"
  echo "PASS: $1"
}

expect_skip() { # name [attempt]
  local got
  got="$(run_script "${2-1}")"
  [[ "$got" -eq 0 ]] || fail "$1: expected exit 0, got $got ($(cat "$case_dir/err"))"
  [[ "$(posts)" -eq 0 ]] || fail "$1: expected no rerun POST"
  grep -q '^skip: ' "$case_dir/out" || fail "$1: missing skip reason"
  echo "PASS: $1"
}

new_case
expect_rerun "lost Mac on a PR run reruns"

new_case
replace coverage "$(job coverage skipped "" 0)"
replace receipt "$(job receipt failure)"
expect_rerun "lost Mac on a push run with a failed receipt reruns"

new_case
replace macos-verify '{"name":"macos-verify","conclusion":"cancelled","runner_name":null,"steps":[]}'
expect_rerun "null runner name reruns"

new_case
replace macos-verify "$(job macos-verify failure)"
expect_skip "Mac job that really failed is left alone"

new_case
replace macos-verify "$(job macos-verify cancelled "" 3)"
expect_skip "Mac job cancelled after it had steps is left alone"

new_case
replace macos-verify "$(job macos-verify cancelled "GitHub Actions 2" 0)"
expect_skip "Mac job cancelled with a runner name is left alone"

new_case
replace macos-verify '{"name":"macos-verify","conclusion":"cancelled","steps":[]}'
expect_skip "Mac job without a runner field is left alone"

new_case
replace website "$(job website failure)"
expect_skip "another failed job blocks the rerun"

new_case
replace qlty "$(job qlty cancelled "" 0)"
expect_skip "another cancelled job blocks the rerun"

new_case
replace qlty '{"name":"qlty","runner_name":"","steps":[]}'
expect_skip "a job without a conclusion blocks the rerun"

new_case
expect_skip "attempt 2 is skipped" 2
[[ ! -s "$case_dir/calls" ]] || fail "attempt 2 made an API call"

new_case
jq -c '.jobs |= map(select(.name != "macos-verify"))' "$case_dir/jobs.json" >"$case_dir/jobs.tmp"
mv "$case_dir/jobs.tmp" "$case_dir/jobs.json"
expect_skip "missing macos-verify is skipped"

new_case
echo '{"total_count":0,"jobs":[]}' >"$case_dir/jobs.json"
expect_skip "empty job list is skipped"

new_case
{ lost_mac_jobs | page; job fuzz failure | page; } >"$case_dir/jobs.json"
expect_skip "failed job on page two blocks the rerun"

new_case
touch "$case_dir/fetch.fail"
[[ "$(run_script 1)" -ne 0 ]] || fail "fetch error must exit non-zero"
[[ "$(posts)" -eq 0 ]] || fail "fetch error must not rerun"
echo "PASS: fetch error fails without a rerun"

new_case
touch "$case_dir/post.fail"
[[ "$(run_script 1)" -ne 0 ]] || fail "rerun POST error must exit non-zero"
grep -Fxq -- "$post" "$case_dir/calls" || fail "rerun POST was not attempted"
echo "PASS: rerun POST error fails"

echo "PASS: unassigned Mac rerun behaves as specified."
