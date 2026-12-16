#!/bin/bash

# Lints Swift sources with the pinned SwiftLint (see scripts/install-swiftlint.sh)
# in strict mode, so warnings fail. Findings recorded in .swiftlint-baseline.json
# are ignored; anything new fails. Rules live in .swiftlint.yml.
#
# Usage: check-swiftlint.sh [all|changed]   (changed lints all when it has no base)
#        check-swiftlint.sh files <path>...   (used by the pre-commit hook)
#        check-swiftlint.sh pushed <updates-file>   (pre-push: lints the Swift
#          files of the commits being pushed, as pushed, not HEAD; the file holds
#          git's pre-push stdin)
# To refresh the baseline after fixing findings (run `all --strict` first and fix
# new findings, since --write-baseline records them too):
#   swiftlint lint --write-baseline .swiftlint-baseline.json

set -euo pipefail

expected_version="0.65.1"

mode="${1:-changed}"
case "$mode" in
  all | changed | files | pushed) ;;
  *)
    echo "Usage: $0 [all|changed] | files <path>... | pushed <updates-file>" >&2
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
if [[ "$mode" == pushed ]]; then
  updates="${2:-}"
  if [[ -z "$updates" || ! -f "$updates" ]]; then
    echo "FAIL: pushed mode needs the pre-push updates file." >&2
    exit 64
  fi
  # shellcheck source=lib/pushed-swift-export.sh
  source "$project_root/scripts/lib/pushed-swift-export.sh"
  export_root="$(mktemp -d "$(cd "$(git rev-parse --git-dir)" && pwd -P)/swiftlint-pushed.XXXXXX")"
  trap '/bin/rm -rf "${export_root:?}"' EXIT
  pushed_swift_export "$updates" "$export_root"
  total=0
  while IFS= read -r dir; do
    pushed=()
    while IFS= read -r -d '' file; do
      pushed+=("$file")
    done <"$dir.list"
    [[ ${#pushed[@]} -gt 0 ]] || continue
    # Baseline paths match the working directory literally, so lint from the
    # export root, where the mirrored paths line up with the baseline's.
    (cd "$dir" && swiftlint lint --strict --quiet --force-exclude \
      --baseline "$dir/.swiftlint-baseline.json" "${pushed[@]}")
    total=$((total + ${#pushed[@]}))
  done <"$export_root/dirs"
  if [[ $total -eq 0 ]]; then
    echo "PASS: no pushed Swift files require a lint check."
  else
    echo "PASS: $total pushed Swift files pass swiftlint."
  fi
  exit 0
fi
if [[ "$mode" == all ]]; then
  swiftlint "${args[@]}"
  echo "PASS: swiftlint found no new violations."
  exit 0
elif [[ "$mode" == files ]]; then
  shift
  # lefthook skips the command when no staged file matches *.swift, so an empty
  # list here is a caller bug, not a clean run.
  if [[ $# -eq 0 ]]; then
    echo "FAIL: files mode needs at least one path." >&2
    exit 64
  fi
  for file in "$@"; do
    if [[ ! -f "$file" ]]; then
      echo "FAIL: $file does not exist." >&2
      exit 1
    fi
    files+=("$file")
  done
else
  base_ref="origin/main"
  if [[ -n "${GITHUB_BASE_REF:-}" ]] &&
     git rev-parse --verify --quiet "origin/$GITHUB_BASE_REF" >/dev/null; then
    base_ref="origin/$GITHUB_BASE_REF"
  fi
  # Without a reliable base, a partial diff could miss earlier Swift commits, so
  # lint everything instead.
  merge_base=""
  if git rev-parse --verify --quiet "$base_ref" >/dev/null; then
    merge_base="$(git merge-base "$base_ref" HEAD 2>/dev/null)" || merge_base=""
  fi
  if [[ -z "$merge_base" ]]; then
    echo "NOTE: no reliable base ($base_ref) for changed mode; linting all Swift files." >&2
    swiftlint "${args[@]}"
    echo "PASS: swiftlint found no new violations."
    exit 0
  fi
  # Capture git's output first: a process substitution would hide its exit status
  # and an empty list would read as a clean run.
  diff_list="$(mktemp "${TMPDIR:-/tmp}/swiftlint-changed.XXXXXX")"
  trap '/bin/rm -f "$diff_list"' EXIT
  if ! git diff --name-only --diff-filter=ACMR -z "$merge_base...HEAD" -- '*.swift' >"$diff_list"; then
    echo "FAIL: git diff could not list changed Swift files." >&2
    exit 1
  fi
  while IFS= read -r -d '' file; do
    [[ -f "$file" ]] && files+=("$file")
  done <"$diff_list"
fi

if [[ ${#files[@]} -eq 0 ]]; then
  echo "PASS: no Swift files require a lint check."
  exit 0
fi

swiftlint "${args[@]}" "${files[@]}"
echo "PASS: ${#files[@]} Swift files pass swiftlint."
