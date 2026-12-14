#!/usr/bin/env bash
# Install an exact SwiftLint release from its GitHub release asset instead of the
# moving Homebrew bottle. Usage: install-swiftlint.sh <version> <sha256> [dest]
# <sha256> is the digest of portable_swiftlint.zip. dest defaults to
# $RUNNER_TEMP/swiftlint-<version>. When GITHUB_PATH is set the directory is
# appended to it. The binary must report exactly <version>.
set -euo pipefail

version="${1:?usage: install-swiftlint.sh <version> <sha256> [dest]}"
sha256="${2:?usage: install-swiftlint.sh <version> <sha256> [dest]}"
dest="${3:-${RUNNER_TEMP:?RUNNER_TEMP or an explicit dest is required}/swiftlint-$version}"

[[ "$sha256" =~ ^[0-9a-f]{64}$ ]] || { echo "::error::sha256 must be 64 lowercase hex digits" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

archive="portable_swiftlint.zip"
curl --fail --silent --show-error --location --retry 3 \
  --output "$work/$archive" \
  "https://github.com/realm/SwiftLint/releases/download/$version/$archive"
(cd "$work" && echo "$sha256  $archive" | shasum -a 256 -c -)

mkdir -p "$work/unpacked"
unzip -q "$work/$archive" -d "$work/unpacked" swiftlint
# Replace only the swiftlint binary: dest may be a shared directory like ~/.local/bin.
mkdir -p "$dest"
staged="$(mktemp "$dest/.swiftlint.XXXXXX")"
trap 'rm -rf "$work" "$staged"' EXIT
cp "$work/unpacked/swiftlint" "$staged"
chmod 755 "$staged"

# Check the staged binary before it replaces anything, so a bad download never
# displaces a working install.
observed="$("$staged" --version)" || observed="(failed to run)"
[[ "$observed" == "$version" ]] || {
  echo "::error::downloaded SwiftLint reports '$observed', expected '$version'; leaving $dest/swiftlint untouched" >&2
  exit 1
}
mv -f "$staged" "$dest/swiftlint"

if [[ -n "${GITHUB_PATH:-}" ]]; then
  echo "$dest" >>"$GITHUB_PATH"
fi
echo "Installed SwiftLint $version at $dest"
