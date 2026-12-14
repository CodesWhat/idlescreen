#!/bin/bash
# Usage: check-build-repeatable.sh [ref]   (default HEAD)
# Exports one commit into two clean directories at different absolute paths,
# builds the unsigned Release IdleScreenApp in each with its own derived-data
# path, then compares the SHA-256 of every file in the two IdleScreen.app
# bundles (the nested saver, agents and helpers included). Exits non-zero if any
# file differs or exists on one side only. Needs no signing credentials; code
# signatures are not part of the question. If the ad-hoc linker signature is
# the only difference in a Mach-O, that file is re-compared with the signature
# removed and reported as SIG-ONLY (still a failure), never as identical.
#
# Known limit: Apple's actool stamps Assets.car with the wall-clock time and
# gives the AppIcon system-appearance renditions random UUID and pid names, so
# two builds of the same source never match byte for byte. SOURCE_DATE_EPOCH
# does not change that. When that is the only difference (checked on the
# `assetutil --info` dump), the file is reported as ACTOOL-ONLY and still
# fails the run unless IDLESCREEN_ALLOW_ACTOOL_NONDETERMINISM=1 is set.
set -euo pipefail

script_root="$(cd "$(dirname "$0")" && pwd)"
project_root="$(cd "$script_root/.." && pwd)"

fail() { echo "FAIL: $*" >&2; exit 1; }

[[ $# -le 1 ]] || { echo "Usage: $0 [ref]" >&2; exit 2; }
ref="${1:-HEAD}"
commit="$(git -C "$project_root" rev-parse --verify "$ref^{commit}")" ||
  fail "cannot resolve $ref"

scratch="$(mktemp -d /tmp/idlescreen-repeatable.XXXXXX)"
# IDLESCREEN_REPEATABLE_KEEP=1 leaves the two build trees behind for diffing.
cleanup() {
  if [[ "${IDLESCREEN_REPEATABLE_KEEP:-}" == 1 ]]; then
    echo "kept build trees in $scratch" >&2
  else
    /bin/rm -rf "${scratch:?}"
  fi
}
trap cleanup EXIT

# Both builds run at the same absolute path, one after the other. The linker
# records the absolute path of every object file in the Mach-O debug map, so
# building at two different paths changes six binaries for a reason that has
# nothing to do with the source. After each build the tree is moved to
# $scratch/<label> and the next build starts from a fresh export.
build_one() {
  local label="$1" work="$scratch/work"
  local src="$work/src" derived="$work/DerivedData"
  mkdir -p "$src" "$derived"
  git -C "$project_root" archive --format=tar "$commit" | /usr/bin/tar -x -C "$src"
  (cd "$src" && /usr/bin/xcrun xcodebuild build \
    -project IdleScreen.xcodeproj -scheme IdleScreenApp -configuration Release \
    -destination 'platform=macOS' -derivedDataPath "$derived" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= \
    >"$scratch/$label.log" 2>&1) ||
    { tail -40 "$scratch/$label.log" >&2; fail "unsigned Release build failed in $label"; }
  [[ -d "$derived/Build/Products/Release/IdleScreen.app" ]] ||
    fail "build $label produced no IdleScreen.app"
  /bin/mkdir "$scratch/$label"
  /bin/mv "$derived/Build/Products/Release/IdleScreen.app" "$scratch/$label/IdleScreen.app"
  /bin/rm -rf "${work:?}"
}

echo "Build repeatability check for $commit (unsigned Release IdleScreenApp)"
build_one a
build_one b

app_a="$scratch/a/IdleScreen.app"
app_b="$scratch/b/IdleScreen.app"

# One line per entry: "<kind> <sha256 or link target> <relative path>".
inventory() {
  local app="$1" rel
  (cd "$app" && LC_ALL=C /usr/bin/find . \( -type f -o -type l \) -print | LC_ALL=C /usr/bin/sort) |
    while IFS= read -r rel; do
      rel="${rel#./}"
      if [[ -L "$app/$rel" ]]; then
        printf 'link %s %s\n' "$(/usr/bin/readlink "$app/$rel")" "$rel"
      else
        printf 'file %s %s\n' "$(/usr/bin/shasum -a 256 "$app/$rel" | /usr/bin/awk '{ print $1 }')" "$rel"
      fi
    done
}
inventory "$app_a" >"$scratch/a.inv"
inventory "$app_b" >"$scratch/b.inv"

# Hash a Mach-O with its signature removed, from a scratch copy.
unsigned_sha() {
  local copy="$scratch/strip.bin"
  /bin/cp "$1" "$copy"
  /usr/bin/codesign --remove-signature "$copy" >/dev/null 2>&1 || true
  /usr/bin/shasum -a 256 "$copy" | /usr/bin/awk '{ print $1 }'
  /bin/rm -f "$copy"
}

# assetutil dump of an asset catalog without the actool-generated randomness:
# the build timestamp, and the digest of any rendition whose name carries a
# random UUID-pid-counter suffix. Every other field must still match.
car_dump() {
  /usr/bin/xcrun assetutil --info "$1" | /usr/bin/awk '
    /"Timestamp"/ { next }
    /"RenditionName"/ && /_[0-9A-F]+-[0-9A-F]+-[0-9A-F]+-[0-9A-F]+-[0-9A-F]+-[0-9]+-[0-9A-Fa-f]+\./ {
      sub(/_[0-9A-F]+-[0-9A-F]+-[0-9A-F]+-[0-9A-F]+-[0-9A-F]+-[0-9]+-[0-9A-Fa-f]+\./, "_RANDOM."); skip = 1 }
    /"SHA1Digest"/ && skip { next }
    /^ *}/ { skip = 0 }
    { print }'
}

# Write the normalized dump of one catalog to a file. The assetutil and awk
# stages both run under pipefail; a failed or empty dump is a failed check, never
# an empty hash that two failures could share.
car_dump_file() {
  local out="$1" car="$2"
  car_dump "$car" >"$out" || fail "assetutil dump or normalization failed for $car"
  [[ -s "$out" ]] || fail "assetutil produced an empty dump for $car"
}

# True when the normalized dumps of one .car match in both builds. Hashes are
# compared only after both dumps succeeded.
car_dumps_match() {
  local rel="$1" dump_a="$scratch/car-a.dump" dump_b="$scratch/car-b.dump" sha_a sha_b
  car_dump_file "$dump_a" "$app_a/$rel"
  car_dump_file "$dump_b" "$app_b/$rel"
  sha_a="$(/usr/bin/shasum -a 256 <"$dump_a")"
  sha_b="$(/usr/bin/shasum -a 256 <"$dump_b")"
  [[ "$sha_a" == "$sha_b" ]]
}

# "<kind> <hash> <path>" -> lookup by path.
lookup() { /usr/bin/awk -v p="$2" 'substr($0, index($0, $3)) == p { print $1 " " $2 }' "$1"; }

total=0 identical=0 different=0 sigonly=0 actool=0 missing=0
printf '%-9s %-64s %s\n' STATUS SHA256 PATH
while IFS= read -r rel; do
  [[ -n "$rel" ]] || continue
  total=$((total + 1))
  line_a="$(lookup "$scratch/a.inv" "$rel")"
  line_b="$(lookup "$scratch/b.inv" "$rel")"
  if [[ -z "$line_a" || -z "$line_b" ]]; then
    missing=$((missing + 1)); printf '%-9s %-64s %s\n' MISSING - "$rel"
  elif [[ "$line_a" == "$line_b" ]]; then
    identical=$((identical + 1)); printf '%-9s %-64s %s\n' identical "${line_a#* }" "$rel"
  elif [[ "$line_a" == file* && "$(/usr/bin/file -b "$app_a/$rel")" == Mach-O* &&
          "$(unsigned_sha "$app_a/$rel")" == "$(unsigned_sha "$app_b/$rel")" ]]; then
    sigonly=$((sigonly + 1)); printf '%-9s %-64s %s\n' SIG-ONLY "${line_a#* }" "$rel"
  elif [[ "$rel" == *.car ]] && car_dumps_match "$rel"; then
    actool=$((actool + 1)); printf '%-9s %s vs %s  %s\n' ACTOOL-ONLY "${line_a#* }" "${line_b#* }" "$rel"
  else
    different=$((different + 1))
    printf '%-9s %s vs %s  %s\n' DIFFERENT "${line_a#* }" "${line_b#* }" "$rel"
  fi
done < <(/usr/bin/sed -E 's/^[a-z]+ [^ ]+ //' "$scratch/a.inv" "$scratch/b.inv" | LC_ALL=C /usr/bin/sort -u)

echo
echo "commit=$commit files=$total identical=$identical signature-only=$sigonly actool-only=$actool different=$different missing=$missing"
if [[ "${IDLESCREEN_ALLOW_ACTOOL_NONDETERMINISM:-}" == 1 ]]; then actool_fails=0; else actool_fails=$actool; fi
if (( different + sigonly + missing + actool_fails > 0 )); then
  fail "the two builds are not bit-for-bit identical"
fi
if (( actool > 0 )); then
  echo "PASS with $actool actool-only difference (Assets.car timestamp and random AppIcon rendition names); the other $identical files are byte-identical."
else
  echo "PASS: all $total files in IdleScreen.app are byte-identical across two clean builds."
fi
