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

# pushed mode: lint the commits being pushed (git's pre-push stdin), not HEAD.
pushed="$scratch/pushed"
/bin/mkdir -p "$pushed/scripts/lib" "$pushed/Sources"
/bin/cp "$scratch/.swiftlint.yml" "$pushed/.swiftlint.yml"
/bin/cp "$project_root/scripts/check-swiftlint.sh" "$pushed/scripts/check-swiftlint.sh"
/bin/cp "$project_root/scripts/pre-push-swift-checks.sh" "$pushed/scripts/pre-push-swift-checks.sh"
/bin/cp "$project_root/scripts/lib/pushed-swift-export.sh" "$pushed/scripts/lib/pushed-swift-export.sh"
printf '[]\n' >"$pushed/.swiftlint-baseline.json"
printf 'let one = 1\n' >"$pushed/Sources/One.swift"
zero="0000000000000000000000000000000000000000"
git_pushed() {
  git -C "$pushed" -c user.name=gate -c user.email=gate@example.invalid "$@"
}
git_pushed init --quiet -b main
git_pushed add .
git_pushed commit --quiet -m base
base_sha="$(git_pushed rev-parse HEAD)"
git_pushed update-ref refs/remotes/origin/dev/v0.1 "$base_sha"
git_pushed switch --quiet -c clean
printf 'let two = 2\n' >"$pushed/Sources/Two.swift"
git_pushed add Sources/Two.swift
git_pushed commit --quiet -m clean
clean_sha="$(git_pushed rev-parse HEAD)"
git_pushed switch --quiet -c dirty "$base_sha"
printf 'let badOptional: Int? = 3\nlet badValue = badOptional!\n' >"$pushed/Sources/Bad.swift"
git_pushed add Sources/Bad.swift
git_pushed commit --quiet -m dirty
dirty_sha="$(git_pushed rev-parse HEAD)"

cd "$pushed"
updates="$scratch/updates"

# HEAD is the clean branch, the dirty one is pushed: it must fail.
git_pushed switch --quiet clean
printf 'refs/heads/dirty %s refs/heads/dirty %s\n' "$dirty_sha" "$zero" >"$updates"
if output="$(./scripts/check-swiftlint.sh pushed "$updates" 2>&1)"; then
  echo "FAIL: pushing a branch other than HEAD with a new violation passed." >&2
  exit 1
fi
if [[ "$output" != *"Bad.swift"*"force_unwrapping"* ]]; then
  echo "FAIL: pushed mode failed without reporting the pushed violation." >&2
  echo "$output" >&2
  exit 1
fi
echo "PASS: a pushed non-HEAD branch with a new violation fails."

# The same push with the remote already at that commit has nothing new to lint.
printf 'refs/heads/dirty %s refs/heads/dirty %s\n' "$dirty_sha" "$dirty_sha" >"$updates"
if ! ./scripts/check-swiftlint.sh pushed "$updates" >/dev/null 2>&1; then
  echo "FAIL: pushed mode linted files the remote already has." >&2
  exit 1
fi
echo "PASS: pushed mode diffs against the remote sha."

# A known remote sha is the base, even when it is not an ancestor of the push.
printf 'refs/heads/dirty %s refs/heads/dirty %s\n' "$dirty_sha" "$clean_sha" >"$updates"
if ./scripts/check-swiftlint.sh pushed "$updates" >/dev/null 2>&1; then
  echo "FAIL: pushed mode missed a violation against a diverged remote sha." >&2
  exit 1
fi
echo "PASS: pushed mode fails against a diverged remote sha."

# A clean pushed branch passes while HEAD's checkout has a violation, committed
# or not.
git_pushed switch --quiet dirty
printf 'refs/heads/clean %s refs/heads/clean %s\n' "$clean_sha" "$zero" >"$updates"
if ! output="$(./scripts/check-swiftlint.sh pushed "$updates" 2>&1)"; then
  echo "FAIL: a clean pushed branch failed because HEAD has a violation." >&2
  echo "$output" >&2
  exit 1
fi
git_pushed switch --quiet clean
printf 'let dirtyOptional: Int? = 4\nlet dirtyValue = dirtyOptional!\n' >"$pushed/Sources/Two.swift"
if ! output="$(./scripts/check-swiftlint.sh pushed "$updates" 2>&1)"; then
  echo "FAIL: a clean pushed branch failed because the working tree has a violation." >&2
  echo "$output" >&2
  exit 1
fi
git_pushed checkout --quiet -- Sources/Two.swift
echo "PASS: a clean pushed branch passes while HEAD and the working tree are dirty."

# Deletions have no commit to lint.
printf '(delete) %s refs/heads/gone %s\n' "$zero" "$dirty_sha" >"$updates"
if ! output="$(./scripts/check-swiftlint.sh pushed "$updates" 2>&1)"; then
  echo "FAIL: a branch deletion failed pushed mode." >&2
  echo "$output" >&2
  exit 1
fi
echo "PASS: a deletion update is ignored."

# No base at all lints every Swift file at the pushed commit.
git_pushed update-ref -d refs/remotes/origin/dev/v0.1
printf 'refs/heads/dirty %s refs/heads/dirty %s\n' "$dirty_sha" "$zero" >"$updates"
if output="$(./scripts/check-swiftlint.sh pushed "$updates" 2>&1)"; then
  echo "FAIL: pushed mode without a base passed over a violation." >&2
  exit 1
fi
if [[ "$output" != *"linting all"* || "$output" != *"Bad.swift"*"force_unwrapping"* ]]; then
  echo "FAIL: pushed mode without a base did not note the fallback and lint everything." >&2
  echo "$output" >&2
  exit 1
fi
git_pushed update-ref refs/remotes/origin/dev/v0.1 "$base_sha"
echo "PASS: pushed mode without a base lints everything."

# The pre-push wrapper reads stdin once: with refs it runs both checks in pushed
# mode, with none it falls back to changed mode.
/bin/cat >"$pushed/scripts/check-swift-format.sh" <<'STUB'
#!/bin/bash
echo "format-stub $1"
STUB
/bin/chmod 755 "$pushed/scripts/check-swift-format.sh"
printf 'refs/heads/clean %s refs/heads/clean %s\n' "$clean_sha" "$zero" >"$updates"
if ! output="$(./scripts/pre-push-swift-checks.sh <"$updates" 2>&1)"; then
  echo "FAIL: the pre-push wrapper failed on a clean push." >&2
  echo "$output" >&2
  exit 1
fi
if [[ "$output" != *"format-stub pushed"* ]]; then
  echo "FAIL: the pre-push wrapper did not hand the pushed refs to the checks." >&2
  echo "$output" >&2
  exit 1
fi
if ! output="$(./scripts/pre-push-swift-checks.sh </dev/null 2>&1)"; then
  echo "FAIL: the pre-push wrapper failed with empty stdin." >&2
  echo "$output" >&2
  exit 1
fi
if [[ "$output" != *"format-stub changed"* ]]; then
  echo "FAIL: the pre-push wrapper did not fall back to changed mode on empty stdin." >&2
  echo "$output" >&2
  exit 1
fi
echo "PASS: empty stdin falls back to changed mode."
