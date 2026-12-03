#!/bin/bash
# Covers r1_resolve_notary_auth with a stub notarytool on PATH: no real
# notarization, no Keychain access.
# shellcheck disable=SC2030,SC2031  # each case runs in a subshell on purpose
set -euo pipefail

script_root="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/r1-release-candidate-common.sh
source "$script_root/r1-release-candidate-common.sh"

scratch_root="$(mktemp -d /tmp/idlescreen-notary-fallback.XXXXXX)"
trap '/bin/rm -rf "${scratch_root:?}"' EXIT

stub_bin="$scratch_root/bin"
mkdir "$stub_bin"
cat >"$stub_bin/notarytool" <<'STUB'
#!/bin/bash
# STUB_PROFILE: ok | missing | broken. STUB_KEY: ok | bad.
echo "$*" >>"$STUB_LOG"
[[ "$1" == history ]] || exit 1
case "$2" in
  --keychain-profile)
    case "$STUB_PROFILE" in
      ok) echo '{"history":[]}'; exit 0 ;;
      missing) echo "Error: No Keychain password item found for profile: $3" >&2; exit 1 ;;
      *) echo "Error: network unreachable" >&2; exit 1 ;;
    esac
    ;;
  --key)
    [[ "$STUB_KEY" == ok ]] || { echo "Error: unauthorized" >&2; exit 1; }
    echo '{"history":[]}'
    ;;
  *) exit 1 ;;
esac
STUB
/bin/chmod +x "$stub_bin/notarytool"

key_file="$scratch_root/AuthKey_TESTKEY123.p8"
echo 'not a real key' >"$key_file"
export STUB_LOG="$scratch_root/calls.log"
valid_key_id=TESTKEY123
valid_issuer=11111111-2222-3333-4444-555555555555

failures=0
: >"$scratch_root/all-stderr"
check() {
  local name="$1" expected_rc="$2" expected_auth="$3" rc=0
  shift 3
  : >"$STUB_LOG"
  r1_resolve_notary_auth idlescreen-test "$scratch_root" "$stub_bin/notarytool" 2>"$scratch_root/stderr" || rc=$?
  if [[ "$rc" != "$expected_rc" || "${r1_notary_auth[*]}" != "$expected_auth" ]]; then
    echo "FAIL: $name (rc=$rc auth='${r1_notary_auth[*]}')" >&2
    cat "$scratch_root/stderr" >>"$scratch_root/all-stderr"
    return 1
  fi
  cat "$scratch_root/stderr" >>"$scratch_root/all-stderr"
  echo "PASS: $name"
}

asc_auth="--key $scratch_root/asc-api-key.p8 --key-id $valid_key_id --issuer $valid_issuer"

# API key configured: it is the default and the profile is never queried.
(
  export IDLESCREEN_ASC_KEY_PATH="$key_file" IDLESCREEN_ASC_KEY_ID="$valid_key_id" IDLESCREEN_ASC_ISSUER_ID="$valid_issuer"

  # A profile that would succeed, or fail any way at all, must not be consulted.
  STUB_PROFILE=ok STUB_KEY=ok check "API key configured and accepted uses the key" 0 "$asc_auth" || exit 1
  grep -q -- '--keychain-profile' "$STUB_LOG" && { echo "FAIL: profile queried despite a configured API key" >&2; exit 1; }

  STUB_PROFILE=broken STUB_KEY=ok check "API key accepted even when the profile is broken" 0 "$asc_auth" || exit 1
  grep -q -- '--keychain-profile' "$STUB_LOG" && { echo "FAIL: profile queried despite a configured API key" >&2; exit 1; }

  # A rejected key must be loud: no fallback to a profile that would work.
  STUB_PROFILE=ok STUB_KEY=bad check "API key rejected fails without falling back to the profile" 1 "$asc_auth" || exit 1
  grep -q -- '--keychain-profile' "$STUB_LOG" && { echo "FAIL: profile queried after the API key was rejected" >&2; exit 1; }
  grep -q 'rejected by notarytool' "$scratch_root/stderr" || { echo "FAIL: no clear error for rejected key" >&2; exit 1; }

  # Later notarytool calls must use a private copy, immune to changes to the original.
  STUB_PROFILE=ok STUB_KEY=ok r1_resolve_notary_auth idlescreen-test "$scratch_root" "$stub_bin/notarytool" 2>/dev/null
  echo 'swapped key' >"$key_file"
  if [[ "$(cat "$scratch_root/asc-api-key.p8")" != 'not a real key' ||
        "$(/usr/bin/stat -f '%Lp' "$scratch_root/asc-api-key.p8")" != 600 ]]; then
    echo "FAIL: the API key copy is not private and independent of the original" >&2
    exit 1
  fi
  echo "PASS: API key copy is private and independent of the original"
  echo 'not a real key' >"$key_file"
) || failures=$((failures + 1))

# Configured but unusable key: fail with the existing messages, no profile query.
(
  export IDLESCREEN_ASC_KEY_PATH="$scratch_root/missing.p8" IDLESCREEN_ASC_KEY_ID="$valid_key_id" IDLESCREEN_ASC_ISSUER_ID="$valid_issuer"
  rc=0
  : >"$STUB_LOG"
  r1_resolve_notary_auth idlescreen-test "$scratch_root" "$stub_bin/notarytool" 2>"$scratch_root/stderr" || rc=$?
  [[ "$rc" == 1 && ! -s "$STUB_LOG" ]] || { echo "FAIL: key file absent (rc=$rc)" >&2; exit 1; }
  echo "PASS: key file absent fails without trying the profile"
  export IDLESCREEN_ASC_KEY_PATH="$key_file" IDLESCREEN_ASC_KEY_ID=short
  rc=0
  r1_resolve_notary_auth idlescreen-test "$scratch_root" "$stub_bin/notarytool" 2>"$scratch_root/stderr" || rc=$?
  [[ "$rc" == 1 && ! -s "$STUB_LOG" ]] || { echo "FAIL: malformed key id (rc=$rc)" >&2; exit 1; }
  echo "PASS: malformed key id fails without trying the profile"
) || failures=$((failures + 1))

# API key not fully configured: the Keychain profile is used.
(
  unset IDLESCREEN_ASC_KEY_PATH IDLESCREEN_ASC_KEY_ID IDLESCREEN_ASC_ISSUER_ID
  STUB_PROFILE=ok STUB_KEY=ok check "no API key and profile ok uses the keychain profile" 0 "--keychain-profile idlescreen-test" || exit 1
  grep -q -- '--key ' "$STUB_LOG" && { echo "FAIL: key tried with no API key configured" >&2; exit 1; }

  STUB_PROFILE=missing STUB_KEY=ok check "no API key and profile missing is blocked" 1 "--keychain-profile idlescreen-test" || exit 1
  grep -q 'IDLESCREEN_ASC_KEY_PATH' "$scratch_root/stderr" || { echo "FAIL: error does not name the env vars" >&2; exit 1; }

  STUB_PROFILE=broken STUB_KEY=ok check "no API key and non-missing profile failure returns 2" 2 "--keychain-profile idlescreen-test" || exit 1
) || failures=$((failures + 1))

# A partly set configuration counts as not configured.
(
  export IDLESCREEN_ASC_KEY_PATH="$key_file" IDLESCREEN_ASC_KEY_ID="$valid_key_id"
  unset IDLESCREEN_ASC_ISSUER_ID
  STUB_PROFILE=ok STUB_KEY=ok check "partial API key configuration uses the keychain profile" 0 "--keychain-profile idlescreen-test" || exit 1
) || failures=$((failures + 1))

# Secrets must never be echoed on stderr.
for secret in "$valid_key_id" "$valid_issuer" "$key_file"; do
  if grep -Fq "$secret" "$scratch_root/all-stderr"; then
    echo "FAIL: stderr leaked a credential value" >&2
    failures=$((failures + 1))
  fi
done

((failures == 0)) || exit 1
echo "PASS: notary credential resolution"
