#!/bin/bash

# Proves the SwiftLint gate in a scratch project: a baselined violation passes,
# a new violation fails, and the `files` mode honors the same baseline.

set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd -P)"

if ! command -v swiftlint >/dev/null 2>&1; then
  echo "FAIL: swiftlint is not installed; see docs/BUILDING.md." >&2
  exit 1
fi

# SwiftLint matches baseline paths against the working directory literally, so the
# scratch project can not sit under a symlinked /tmp or /var.
scratch="$(mktemp -d "${RUNNER_TEMP:-$HOME/Library/Caches}/idlescreen-swiftlint-gate.XXXXXX")"
trap '/bin/rm -rf "${scratch:?}"' EXIT

/bin/mkdir -p "$scratch/scripts" "$scratch/Sources"
/bin/cp "$project_root/.swiftlint.yml" "$scratch/.swiftlint.yml"
/bin/cp "$project_root/scripts/check-swiftlint.sh" "$scratch/scripts/check-swiftlint.sh"

cat >"$scratch/Sources/Legacy.swift" <<'EOF'
let legacyValues = [1, 2, 3]
let legacyIsEmpty = legacyValues.count == 0
EOF

cd "$scratch"
swiftlint lint --quiet --write-baseline .swiftlint-baseline.json >/dev/null 2>&1 || true
if ! /usr/bin/grep -q empty_count .swiftlint-baseline.json; then
  echo "FAIL: the scratch baseline did not record the legacy violation." >&2
  exit 1
fi

if ! ./scripts/check-swiftlint.sh all >/dev/null 2>&1; then
  echo "FAIL: a baselined violation failed the gate." >&2
  exit 1
fi
echo "PASS: baselined violation is accepted."

cat >"$scratch/Sources/Fresh.swift" <<'EOF'
let freshValues = [4, 5, 6]
let freshIsEmpty = freshValues.count == 0
EOF

if ./scripts/check-swiftlint.sh all >/dev/null 2>&1; then
  echo "FAIL: a new violation passed the gate in all mode." >&2
  exit 1
fi
echo "PASS: new violation fails in all mode."

if ./scripts/check-swiftlint.sh files Sources/Fresh.swift >/dev/null 2>&1; then
  echo "FAIL: a new violation passed the gate in files mode." >&2
  exit 1
fi
echo "PASS: new violation fails in files mode."

if ! ./scripts/check-swiftlint.sh files Sources/Legacy.swift >/dev/null 2>&1; then
  echo "FAIL: a baselined violation failed the gate in files mode." >&2
  exit 1
fi
echo "PASS: baselined violation is accepted in files mode."
