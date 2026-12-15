#!/bin/bash
# The pre-push swift-format and swiftlint checks. git hands pre-push the refs
# being pushed on stdin, and stdin can only be read once, so this reads it here
# and gives both checks the same copy. They then check the pushed commits as
# pushed instead of whatever is checked out. With no stdin (a manual
# `lefthook run pre-push`) they fall back to `changed`, which checks HEAD.
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd -P)"
cd "$project_root"

updates="$(mktemp "$(cd "$(git rev-parse --git-dir)" && pwd -P)/pre-push-updates.XXXXXX")"
trap '/bin/rm -f "${updates:?}"' EXIT
if [[ ! -t 0 ]]; then
  cat >"$updates"
fi

if [[ -s "$updates" ]]; then
  ./scripts/check-swift-format.sh pushed "$updates"
  ./scripts/check-swiftlint.sh pushed "$updates"
else
  ./scripts/check-swift-format.sh changed
  ./scripts/check-swiftlint.sh changed
fi
