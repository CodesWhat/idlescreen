#!/bin/bash
# Regenerates website/dist/assets/shots/*.webp from IdleScreen's own renderers
# (Metal for the character scenes, WebKit for the 3D planted tank).
# Renders offscreen through SiteCaptureTests (Tests/IdleScreenRendererTests), then
# converts the PNGs to WebP: lossless for the character scenes, quality 90 for the
# 3D tank, whose shading is about 800 KB lossless. The existing images are replaced only after
# every shot has rendered and converted. Set IDLESCREEN_DERIVED_DATA to build
# somewhere other than Xcode's default DerivedData. Needs Xcode, a generated project (xcodegen)
# and cwebp (`brew install webp`).
# Usage: website/scripts/capture-site-images.sh
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
raw="$(mktemp -d /tmp/idlescreen-site-capture.XXXXXX)"
trap 'rm -rf "$raw"' EXIT
out="$repo/website/dist/assets/shots"
mkdir -p "$out"
shots="warp-phosphor aquarium-dutch-garden pixel-materials-sand-water pulse-blueprint"

cd "$repo"
TEST_RUNNER_IDLESCREEN_SITE_CAPTURE_DIR="$raw" xcodebuild test \
  -project IdleScreen.xcodeproj -scheme IdleScreenRenderer \
  -only-testing:IdleScreenRendererTests/SiteCaptureTests \
  -destination 'platform=macOS' \
  ${IDLESCREEN_DERIVED_DATA:+-derivedDataPath "$IDLESCREEN_DERIVED_DATA"} >"$raw/xcodebuild.log" 2>&1 ||
  { tail -40 "$raw/xcodebuild.log" >&2; exit 1; }

for name in $shots; do
  [[ -s "$raw/$name.png" ]] || { echo "capture missing: $name" >&2; exit 1; }
  if [[ $name == aquarium-* ]]; then
    cwebp -quiet -q 90 -m 6 -sharp_yuv "$raw/$name.png" -o "$raw/$name.webp"
  else
    cwebp -quiet -lossless -z 9 "$raw/$name.png" -o "$raw/$name.webp"
  fi
done

rm -f "$out"/*.webp
for name in $shots; do
  cp "$raw/$name.webp" "$out/$name.webp"
  echo "wrote $out/$name.webp"
done
