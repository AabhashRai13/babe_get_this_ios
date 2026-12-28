#!/usr/bin/env bash
# Uploads build/release/BabeGetThis.ipa to App Store Connect, where it appears under TestFlight
# once Apple has processed it.
#
# Reads: ASC_API_KEY_P8 (the contents of the AuthKey file), ASC_KEY_ID, ASC_ISSUER_ID, RUNNER_TEMP
set -euo pipefail
: "${ASC_API_KEY_P8:?}" "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}" "${RUNNER_TEMP:?}"
ROOT="$(git rev-parse --show-toplevel)"
IPA="$ROOT/build/release/BabeGetThis.ipa"
KEYS_DIR="$RUNNER_TEMP/private_keys"

[ -f "$IPA" ] || { echo "UPLOAD FAIL: $IPA is missing, run scripts/release/build-ipa.sh first" >&2; exit 1; }

mkdir -p "$KEYS_DIR" && chmod 700 "$KEYS_DIR"
trap 'rm -rf "$KEYS_DIR"' EXIT
(umask 077 && printf '%s\n' "$ASC_API_KEY_P8" > "$KEYS_DIR/AuthKey_$ASC_KEY_ID.p8")

API_PRIVATE_KEYS_DIR="$KEYS_DIR" xcrun altool --upload-app -f "$IPA" -t ios \
  --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
echo "UPLOAD PASS: Apple is processing the build; it shows up in TestFlight in a few minutes."
