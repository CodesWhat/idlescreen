#!/usr/bin/env bash
# Install an exact Muter release from its GitHub release asset. Usage:
# install-muter.sh <version> <sha256> [dest]
# dest defaults to $RUNNER_TEMP/muter-<version>. When GITHUB_PATH is set the
# directory is appended to it. The binary must report exactly <version>.
set -euo pipefail

version="${1:?usage: install-muter.sh <version> <sha256> [dest]}"
sha256="${2:?usage: install-muter.sh <version> <sha256> [dest]}"
dest="${3:-${RUNNER_TEMP:?RUNNER_TEMP or an explicit dest is required}/muter-$version}"

[[ "$sha256" =~ ^[0-9a-f]{64}$ ]] || { echo "::error::sha256 must be 64 lowercase hex digits" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

archive="muter-$version-macos-universal.tar.gz"
curl --fail --silent --show-error --location --retry 3 \
  --output "$work/$archive" \
  "https://github.com/muter-mutation-testing/muter/releases/download/$version/$archive"
(cd "$work" && echo "$sha256  $archive" | shasum -a 256 -c -)

mkdir -p "$work/unpacked"
tar -xzf "$work/$archive" -C "$work/unpacked" muter
# Replace only the muter binary: dest may be a shared directory like ~/.local/bin.
mkdir -p "$dest"
staged="$(mktemp "$dest/.muter.XXXXXX")"
trap 'rm -rf "$work" "$staged"' EXIT
cp "$work/unpacked/muter" "$staged"
chmod 755 "$staged"
mv -f "$staged" "$dest/muter"

observed="$("$dest/muter" --version)"
[[ "$observed" == "$version" ]] || {
  echo "::error::installed Muter reports '$observed', expected '$version'" >&2
  exit 1
}

if [[ -n "${GITHUB_PATH:-}" ]]; then
  echo "$dest" >>"$GITHUB_PATH"
fi
echo "Installed Muter $version at $dest"
