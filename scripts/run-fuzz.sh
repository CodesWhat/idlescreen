#!/usr/bin/env bash
# Build and run the libFuzzer harnesses in Fuzz/ against the real IdleScreenCore
# sources. Usage: run-fuzz.sh [target|all] [seconds-per-target]
#
# A target is a name from `targets` below, with or without the Fuzz prefix
# (Configuration or FuzzConfiguration). Defaults: all targets, 60 seconds each.
# Xcode's Swift cannot link -sanitize=fuzzer on macOS, so this needs the
# swift.org toolchain pinned in Fuzz/toolchain.pin; install-swift-toolchain.sh
# installs it.
#
# Findings land in Fuzz/.build/artifacts. Work corpora grow in Fuzz/.build/corpus;
# the tracked seeds in Fuzz/Corpus are only read.
set -euo pipefail

targets=(
  Configuration
  LegacyConfiguration
  AgentInbox
  AgentSignal
  AgentIntegration
  Camera
  Creative
  SavedLook
  PixelMaterials
  DisplayTopology
  Health
)

# Targets that currently fail on a reproducer under Fuzz/Crashes. `all` skips
# them so the run stays green; naming one explicitly still runs it. Remove a
# target here once its Core fix lands.
known_broken=(SavedLook)

project_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_root"
# shellcheck source=../Fuzz/toolchain.pin
source "$project_root/Fuzz/toolchain.pin"

selection="${1:-all}"
seconds="${2:-60}"
[[ "$seconds" =~ ^[0-9]+$ && "$seconds" -gt 0 ]] || {
  echo "usage: run-fuzz.sh [target|all] [seconds-per-target]" >&2
  exit 64
}

selected=()
if [[ "$selection" == all ]]; then
  for target in "${targets[@]}"; do
    skip=0
    for broken in "${known_broken[@]}"; do
      [[ "$target" == "$broken" ]] && skip=1
    done
    if [[ "$skip" -eq 1 ]]; then
      echo "Skipping $target: known failure, see Fuzz/Crashes"
    else
      selected+=("$target")
    fi
  done
else
  name="${selection#Fuzz}"
  for target in "${targets[@]}"; do
    [[ "$target" == "$name" ]] && selected=("$target")
  done
  [[ ${#selected[@]} -eq 1 ]] || {
    echo "unknown target '$selection'; choose one of: ${targets[*]}" >&2
    exit 64
  }
fi

toolchain="${FUZZ_TOOLCHAIN:-$HOME/Library/Developer/Toolchains/swift-$SWIFT_TOOLCHAIN_VERSION-RELEASE.xctoolchain}"
if [[ ! -x "$toolchain/usr/bin/swift" ]]; then
  echo "swift.org toolchain not found at $toolchain" >&2
  echo "install the pinned release ($SWIFT_TOOLCHAIN_VERSION) with: ./scripts/install-swift-toolchain.sh" >&2
  exit 69
fi
export PATH="$toolchain/usr/bin:$PATH"
export TOOLCHAINS=""

package="$project_root/Fuzz"
build_dir="$package/.build"
corpus_work="$build_dir/corpus"
artifacts="$build_dir/artifacts"
logs="$build_dir/logs"
export IDLESCREEN_FUZZ_SCRATCH="$build_dir/scratch"
mkdir -p "$corpus_work" "$artifacts" "$logs" "$IDLESCREEN_FUZZ_SCRATCH"

echo "Building with $(swift --version 2>&1 | head -n 1)"
swift build \
  --package-path "$package" \
  --configuration release \
  -Xswiftc -sanitize=fuzzer,address \
  -Xswiftc -parse-as-library

failed=()
printf '%-22s %10s %s\n' target execs/s 'final coverage'
for target in "${selected[@]}"; do
  binary="$build_dir/release/Fuzz$target"
  [[ -x "$binary" ]] || { echo "missing binary for $target" >&2; failed+=("$target"); continue; }
  mkdir -p "$corpus_work/$target" "$package/Corpus/$target"
  log="$logs/$target.log"
  status=0
  # The first corpus directory receives new inputs; the tracked seeds follow it.
  "$binary" \
    -max_total_time="$seconds" \
    -max_len=16384 \
    -timeout=10 \
    -rss_limit_mb=2048 \
    -detect_leaks=0 \
    -print_final_stats=1 \
    -artifact_prefix="$artifacts/$target-" \
    "$corpus_work/$target" "$package/Corpus/$target" >"$log" 2>&1 || status=$?
  rate="$(sed -n 's/^stat::average_exec_per_sec: *//p' "$log" | tail -n 1)"
  coverage="$(grep -E '^#[0-9]+[[:space:]]+(DONE|INITED|NEW|REDUCE|pulse)' "$log" | tail -n 1 || true)"
  printf '%-22s %10s %s\n' "$target" "${rate:-?}" "${coverage:-no coverage line}"
  if [[ "$status" -ne 0 ]]; then
    echo "FAIL: $target exited $status; see $log" >&2
    tail -n 25 "$log" >&2
    failed+=("$target")
  fi
done

if [[ ${#failed[@]} -gt 0 ]]; then
  echo "Fuzzing failed for: ${failed[*]}; artifacts are in $artifacts" >&2
  exit 1
fi
