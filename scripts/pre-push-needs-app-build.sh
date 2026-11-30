#!/usr/bin/env bash
# Exits 0 when the commits being pushed touch the app's sources, resources or
# project (including deletions), 1 when they don't. Builds when unsure.
set -euo pipefail

base=""
if upstream="$(git rev-parse --verify --quiet '@{upstream}')"; then
  base="$upstream"
else
  for candidate in origin/dev/v0.1 origin/main; do
    if git rev-parse --verify --quiet "$candidate" >/dev/null; then
      base="$candidate"
      break
    fi
  done
fi
[[ -n "$base" ]] || exit 0

merge_base="$(git merge-base "$base" HEAD 2>/dev/null)" || exit 0
changed="$(git diff --name-only --no-renames "$merge_base" HEAD)" || exit 0

while IFS= read -r path; do
  case "$path" in
    Sources/* | Products/* | Support/* | Tests/* | project.yml | IdleScreen.xcodeproj/*)
      exit 0
      ;;
  esac
done <<<"$changed"
exit 1
