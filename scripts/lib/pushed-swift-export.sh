#!/bin/bash
# Sourced by check-swiftlint.sh and check-swift-format.sh for their `pushed` mode.
#
# pushed_swift_export <updates-file> <dest-root> exports the Swift files each
# pre-push ref update would publish, as they are at the pushed commit, so the
# checks lint what is being pushed instead of the working tree or HEAD.
#
# <updates-file> holds git's pre-push stdin: `<local ref> <local sha> <remote
# ref> <remote sha>` per line. Deletions are skipped. The base is the remote sha
# when this clone has it, else the merge-base with origin/dev/v0.1 (or
# origin/main); with neither, every Swift file at the pushed commit is exported
# so a missing base fails closed.
#
# For update N it writes <dest-root>/N/ (mirrored relative paths, plus the
# commit's lint and format config when it has them), <dest-root>/N.list (NUL
# separated Swift paths) and appends <dest-root>/N to <dest-root>/dirs.

pushed_swift_export() {
  local updates="$1" dest="$2"
  local n=0 local_ref local_sha remote_ref remote_sha sha base ref dir list path cfg

  : >"$dest/dirs"
  while read -r local_ref local_sha remote_ref remote_sha; do
    [[ -n "${local_sha:-}" ]] || continue
    if [[ "$local_sha" =~ ^0+$ ]]; then
      echo "NOTE: skipping deletion of ${remote_ref:-$local_ref}." >&2
      continue
    fi
    if ! sha="$(git rev-parse --verify --quiet "$local_sha^{commit}")"; then
      echo "NOTE: $local_ref ($local_sha) is not a commit; nothing to lint." >&2
      continue
    fi

    base=""
    if [[ -n "${remote_sha:-}" && ! "$remote_sha" =~ ^0+$ ]] &&
       git cat-file -e "$remote_sha^{commit}" 2>/dev/null; then
      base="$remote_sha"
    else
      for ref in origin/dev/v0.1 origin/main; do
        if git rev-parse --verify --quiet "$ref" >/dev/null; then
          base="$(git merge-base "$ref" "$sha" 2>/dev/null)" || base=""
          [[ -n "$base" ]] && break
        fi
      done
    fi

    n=$((n + 1))
    dir="$dest/$n"
    list="$dest/$n.list"
    /bin/mkdir -p "$dir"
    # Capture git's output first so a failure can't read as an empty list.
    if [[ -n "$base" ]]; then
      if ! git diff --name-only --diff-filter=ACMR -z "$base..$sha" -- '*.swift' >"$list"; then
        echo "FAIL: git diff could not list the Swift files pushed for $local_ref." >&2
        return 1
      fi
    else
      echo "NOTE: no reliable base for $local_ref; linting all its Swift files." >&2
      if ! git ls-tree -r -z --name-only "$sha" >"$list.all"; then
        echo "FAIL: git ls-tree could not list the Swift files at $local_ref." >&2
        return 1
      fi
      : >"$list"
      while IFS= read -r -d '' path; do
        [[ "$path" == *.swift ]] && printf '%s\0' "$path" >>"$list"
      done <"$list.all"
    fi

    while IFS= read -r -d '' path; do
      /bin/mkdir -p "$dir/$(dirname "$path")"
      if ! git show "$sha:$path" >"$dir/$path"; then
        echo "FAIL: could not read $path at $sha." >&2
        return 1
      fi
    done <"$list"

    # Lint with the pushed commit's own config; fall back to the working tree's.
    for cfg in .swiftlint.yml .swiftlint-baseline.json .swift-format-baseline; do
      if git cat-file -e "$sha:$cfg" 2>/dev/null; then
        git show "$sha:$cfg" >"$dir/$cfg"
      elif [[ -f "$cfg" ]]; then
        /bin/cp "$cfg" "$dir/$cfg"
      fi
    done
    echo "$dir" >>"$dest/dirs"
  done <"$updates"
}
