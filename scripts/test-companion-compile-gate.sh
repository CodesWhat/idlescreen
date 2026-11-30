#!/bin/bash

set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
if [[ -n "${1:-}" ]]; then
  artifact_root="$1"
else
  # A temp root this script made is its own to clean up. DerivedData is the
  # bulk (hundreds of MB a run) and goes on every exit; the log stays because
  # every outcome below prints it as evidence. A caller's root is left alone.
  artifact_root="$(mktemp -d /tmp/idlescreen-companion-compile-gate.XXXXXX)"
  cleanup_own_root() {
    /bin/rm -rf "$artifact_root/DerivedData"
  }
  trap cleanup_own_root EXIT
fi
project="$project_root/IdleScreen.xcodeproj"
log_path="$artifact_root/xcodebuild.log"

/bin/mkdir -p "$artifact_root"

# CI sets this on push to collect coverage from the same run.
coverage_args=()
if [[ -n "${IDLESCREEN_COVERAGE_RESULT_BUNDLE:-}" ]]; then
  coverage_args=(-enableCodeCoverage YES -resultBundlePath "$IDLESCREEN_COVERAGE_RESULT_BUNDLE")
fi

set +e
xcodebuild test \
  -project "$project" \
  -scheme IdleScreenAppCompileGate \
  -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath "$artifact_root/DerivedData" \
  ${coverage_args[@]+"${coverage_args[@]}"} \
  CODE_SIGNING_ALLOWED=NO \
  SWIFT_TREAT_WARNINGS_AS_ERRORS=YES \
  2>&1 | /usr/bin/tee "$log_path"
build_status=${PIPESTATUS[0]}
set -e

if ((build_status != 0)); then
  echo "FAIL: companion compile gate did not build and test successfully." >&2
  echo "Evidence: $log_path" >&2
  exit "$build_status"
fi

if /usr/bin/grep -Eq 'RegisterWithLaunchServices|(^|[^[:alnum:]_])lsregister([^[:alnum:]_]|$)' "$log_path"; then
  echo "FAIL: companion compile gate invoked Launch Services registration." >&2
  echo "Evidence: $log_path" >&2
  exit 1
fi

if /usr/bin/grep -Eq 'IdleScreen\.app|IdleScreenScreenSaver\.appex|IdleScreenCameraAgent\.app' "$log_path"; then
  echo "FAIL: companion compile gate produced an application or extension bundle." >&2
  echo "Evidence: $log_path" >&2
  exit 1
fi

if /usr/bin/grep -Fq "$project_root/Products/IdleScreenApp/Info.plist" "$log_path"; then
  echo "FAIL: companion compile gate reused application bundle metadata." >&2
  echo "Evidence: $log_path" >&2
  exit 1
fi

if ! /usr/bin/grep -Eq 'Test run with [1-9][0-9]* tests? in [1-9][0-9]* suites? passed' "$log_path"; then
  echo "FAIL: companion compile gate did not execute its smoke tests." >&2
  echo "Evidence: $log_path" >&2
  exit 1
fi

echo "PASS: companion sources compiled and smoke-tested without an application product."
echo "PASS: build log contains no RegisterWithLaunchServices or lsregister command."
echo "Evidence: $log_path"
