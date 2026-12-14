#!/bin/bash

# Proves the SwiftLint gate in a scratch project: a baselined violation passes,
# a new violation fails, and the `files` mode honors the same baseline. The
# fixtures use force_unwrapping, a warning-level rule, so they only fail because
# the gate runs in strict mode. File-selection failures must fail the gate too.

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
let legacyOptional: Int? = 1
let legacyValue = legacyOptional!
EOF

cd "$scratch"
swiftlint lint --quiet --write-baseline .swiftlint-baseline.json >/dev/null 2>&1 || true
if ! /usr/bin/grep -q force_unwrapping .swiftlint-baseline.json; then
  echo "FAIL: the scratch baseline did not record the legacy force_unwrapping violation." >&2
  exit 1
fi

if ! ./scripts/check-swiftlint.sh all >/dev/null 2>&1; then
  echo "FAIL: a baselined violation failed the gate." >&2
  exit 1
fi
echo "PASS: baselined violation is accepted."

cat >"$scratch/Sources/Fresh.swift" <<'EOF'
let freshOptional: Int? = 2
let freshValue = freshOptional!
EOF

if output="$(./scripts/check-swiftlint.sh all 2>&1)"; then
  echo "FAIL: a new warning-level violation passed the gate in all mode." >&2
  exit 1
fi
if [[ "$output" != *"Fresh.swift"*"force_unwrapping"* ]]; then
  echo "FAIL: all mode failed without reporting the new force_unwrapping violation." >&2
  echo "$output" >&2
  exit 1
fi
echo "PASS: new warning-level violation fails in all mode."

if output="$(./scripts/check-swiftlint.sh files Sources/Fresh.swift 2>&1)"; then
  echo "FAIL: a new warning-level violation passed the gate in files mode." >&2
  exit 1
fi
if [[ "$output" != *"Fresh.swift"*"force_unwrapping"* ]]; then
  echo "FAIL: files mode failed without reporting the new force_unwrapping violation." >&2
  echo "$output" >&2
  exit 1
fi
echo "PASS: new warning-level violation fails in files mode."

if ! ./scripts/check-swiftlint.sh files Sources/Legacy.swift >/dev/null 2>&1; then
  echo "FAIL: a baselined violation failed the gate in files mode." >&2
  exit 1
fi
echo "PASS: baselined violation is accepted in files mode."

if output="$(./scripts/check-swiftlint.sh files Sources/Legacy.swift Sources/Missing.swift 2>&1)"; then
  echo "FAIL: a missing path passed the gate in files mode." >&2
  exit 1
fi
if [[ "$output" != *"Sources/Missing.swift does not exist"* ]]; then
  echo "FAIL: files mode failed without naming the missing path." >&2
  echo "$output" >&2
  exit 1
fi
echo "PASS: missing path fails in files mode."

if ./scripts/check-swiftlint.sh files >/dev/null 2>&1; then
  echo "FAIL: files mode with no paths passed the gate." >&2
  exit 1
fi
echo "PASS: empty path list fails in files mode."

# changed mode: a failing `git diff` must fail the gate, not read as "no files".
changed="$scratch/changed"
/bin/mkdir -p "$changed/scripts" "$changed/Sources" "$scratch/stubs"
/bin/cp "$scratch/.swiftlint.yml" "$changed/.swiftlint.yml"
/bin/cp "$scratch/scripts/check-swiftlint.sh" "$changed/scripts/check-swiftlint.sh"
printf '[]\n' >"$changed/.swiftlint-baseline.json"
printf 'let one = 1\n' >"$changed/Sources/One.swift"
git -C "$changed" init --quiet
git -C "$changed" add .
git -C "$changed" -c user.name=gate -c user.email=gate@example.invalid commit --quiet -m one
printf 'let two = 2\n' >"$changed/Sources/Two.swift"
git -C "$changed" add Sources/Two.swift
git -C "$changed" -c user.name=gate -c user.email=gate@example.invalid commit --quiet -m two
git -C "$changed" update-ref refs/remotes/origin/main HEAD^

real_git="$(command -v git)"
cat >"$scratch/stubs/git" <<EOF
#!/bin/bash
for arg in "\$@"; do
  if [[ "\$arg" == diff ]]; then
    echo "stub: git diff failed" >&2
    exit 128
  fi
done
exec "$real_git" "\$@"
EOF
/bin/chmod 755 "$scratch/stubs/git"

cd "$changed"
if ! ./scripts/check-swiftlint.sh changed >/dev/null 2>&1; then
  echo "FAIL: changed mode failed on a clean change." >&2
  exit 1
fi
echo "PASS: clean change passes in changed mode."

if output="$(PATH="$scratch/stubs:$PATH" ./scripts/check-swiftlint.sh changed 2>&1)"; then
  echo "FAIL: changed mode passed when git diff failed." >&2
  exit 1
fi
if [[ "$output" != *"git diff could not list changed Swift files"* ]]; then
  echo "FAIL: changed mode failed without reporting the git diff failure." >&2
  echo "$output" >&2
  exit 1
fi
echo "PASS: git diff failure fails in changed mode."

# changed mode with no reliable base must lint everything, not diff against HEAD^.
git -C "$changed" update-ref -d refs/remotes/origin/main
printf 'let badOptional: Int? = 3\nlet badValue = badOptional!\n' >"$changed/Sources/One.swift"
if output="$(./scripts/check-swiftlint.sh changed 2>&1)"; then
  echo "FAIL: changed mode without a base passed over a violation outside HEAD^..HEAD." >&2
  exit 1
fi
if [[ "$output" != *"linting all"* || "$output" != *"One.swift"*"force_unwrapping"* ]]; then
  echo "FAIL: changed mode without a base did not note the fallback and lint everything." >&2
  echo "$output" >&2
  exit 1
fi
echo "PASS: missing base lints everything in changed mode."
