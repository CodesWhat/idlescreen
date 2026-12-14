#!/bin/bash

# Lints Swift sources with the pinned SwiftLint (see scripts/install-swiftlint.sh)
# in strict mode, so warnings fail. Findings recorded in .swiftlint-baseline.json
# are ignored; anything new fails. Rules live in .swiftlint.yml.
#
# Usage: check-swiftlint.sh [all|changed]
#        check-swiftlint.sh files <path>...   (used by the pre-commit hook)
# To refresh the baseline after fixing findings:
#   swiftlint lint --write-baseline .swiftlint-baseline.json

set -euo pipefail

expected_version="0.65.1"

mode="${1:-changed}"
case "$mode" in
  all | changed | files) ;;
  *)
    echo "Usage: $0 [all|changed] | files <path>..." >&2
    exit 64
    ;;
esac

project_root="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$project_root"

if ! command -v swiftlint >/dev/null 2>&1; then
  echo "FAIL: swiftlint is not installed (expected $expected_version). Run scripts/install-swiftlint.sh or see docs/BUILDING.md." >&2
  exit 1
fi
observed_version="$(swiftlint --version)"
if [[ "$observed_version" != "$expected_version" ]]; then
  if [[ -n "${CI:-}" ]]; then
    echo "FAIL: swiftlint $observed_version is installed, expected $expected_version." >&2
    exit 1
  fi
  echo "WARN: swiftlint $observed_version is installed, expected $expected_version; findings may differ from CI." >&2
fi

baseline="$project_root/.swiftlint-baseline.json"
args=(lint --strict --quiet --force-exclude --baseline "$baseline")

files=()
if [[ "$mode" == all ]]; then
  swiftlint "${args[@]}"
  echo "PASS: swiftlint found no new violations."
  exit 0
elif [[ "$mode" == files ]]; then
  shift
  for file in "$@"; do
    [[ -f "$file" ]] && files+=("$file")
  done
else
  base_ref="origin/main"
  if [[ -n "${GITHUB_BASE_REF:-}" ]] &&
     git rev-parse --verify --quiet "origin/$GITHUB_BASE_REF" >/dev/null; then
    base_ref="origin/$GITHUB_BASE_REF"
  fi
  if ! git rev-parse --verify --quiet "$base_ref" >/dev/null; then
    base_ref="HEAD^"
  fi
  merge_base="$(git merge-base "$base_ref" HEAD)"
  while IFS= read -r -d '' file; do
    [[ -f "$file" ]] && files+=("$file")
  done < <(git diff --name-only --diff-filter=ACMR -z "$merge_base...HEAD" -- '*.swift')
fi

if [[ ${#files[@]} -eq 0 ]]; then
  echo "PASS: no Swift files require a lint check."
  exit 0
fi

swiftlint "${args[@]}" "${files[@]}"
echo "PASS: ${#files[@]} Swift files pass swiftlint."
