#!/usr/bin/env bash
# Install an exact swift.org open-source toolchain for macOS into the current
# user's ~/Library/Developer/Toolchains, which needs no sudo. Xcode's Swift
# cannot link -sanitize=fuzzer, so the libFuzzer harnesses in Fuzz/ need this.
# Usage: install-swift-toolchain.sh [<version> <sha256>]
# With no arguments it installs the release pinned in Fuzz/toolchain.pin.
# The installed compiler must report exactly <version>.
set -euo pipefail

project_root="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=../Fuzz/toolchain.pin
source "$project_root/Fuzz/toolchain.pin"
version="${1:-$SWIFT_TOOLCHAIN_VERSION}"
sha256="${2:-$SWIFT_TOOLCHAIN_SHA256}"

[[ "$sha256" =~ ^[0-9a-f]{64}$ ]] || { echo "::error::sha256 must be 64 lowercase hex digits" >&2; exit 1; }
[[ "$version" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || { echo "::error::version must look like 6.4.2" >&2; exit 1; }

toolchain="$HOME/Library/Developer/Toolchains/swift-$version-RELEASE.xctoolchain"
if [[ -x "$toolchain/usr/bin/swiftc" ]]; then
  echo "Swift $version toolchain already installed at $toolchain"
  exit 0
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

pkg="swift-$version-RELEASE-osx.pkg"
curl --fail --silent --show-error --location --retry 3 \
  --output "$work/$pkg" \
  "https://download.swift.org/swift-$version-release/xcode/swift-$version-RELEASE/$pkg"
(cd "$work" && echo "$sha256  $pkg" | shasum -a 256 -c -)

installer -pkg "$work/$pkg" -target CurrentUserHomeDirectory

observed="$("$toolchain/usr/bin/swiftc" --version 2>&1 | head -n 1)"
[[ "$observed" == *"Swift version $version "* ]] || {
  echo "::error::installed compiler reports '$observed', expected Swift $version" >&2
  exit 1
}
echo "Installed Swift $version at $toolchain"
