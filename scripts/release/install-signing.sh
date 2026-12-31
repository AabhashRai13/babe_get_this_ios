#!/usr/bin/env bash
# Puts the Apple Distribution certificate and the App Store profile where xcodebuild finds them.
# For a CI runner: it creates a keychain and puts it first in the user's keychain search list.
#
# Reads: DISTRIBUTION_CERTIFICATE_P12_BASE64, DISTRIBUTION_CERTIFICATE_PASSWORD,
#        APP_STORE_PROFILE_BASE64, RUNNER_TEMP
set -euo pipefail
: "${DISTRIBUTION_CERTIFICATE_P12_BASE64:?}" "${DISTRIBUTION_CERTIFICATE_PASSWORD:?}"
: "${APP_STORE_PROFILE_BASE64:?}" "${RUNNER_TEMP:?}"

KEYCHAIN="$RUNNER_TEMP/release.keychain-db"
KEYCHAIN_PASSWORD="$(uuidgen)"
CERTIFICATE="$RUNNER_TEMP/distribution.p12"
PROFILE="$RUNNER_TEMP/app-store.mobileprovision"
PROFILES_DIR="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"

umask 077
trap 'rm -f "$CERTIFICATE" "$PROFILE"' EXIT

create_keychain() {
  security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
  security set-keychain-settings -lut 21600 "$KEYCHAIN"
  security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"
}

import_certificate() {
  printf '%s' "$DISTRIBUTION_CERTIFICATE_P12_BASE64" | base64 --decode > "$CERTIFICATE"
  security import "$CERTIFICATE" -P "$DISTRIBUTION_CERTIFICATE_PASSWORD" -f pkcs12 \
    -T /usr/bin/codesign -k "$KEYCHAIN" >/dev/null
  rm -f "$CERTIFICATE"
  security set-key-partition-list -S apple-tool:,apple: -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
}

put_keychain_first_in_search_list() {
  local others=() path
  while IFS= read -r path; do
    [ "$path" = "$KEYCHAIN" ] || others+=("$path")
  done < <(security list-keychains -d user | sed -E 's/^ *"(.*)"$/\1/')
  security list-keychains -d user -s "$KEYCHAIN" ${others[@]+"${others[@]}"}
}

require_valid_distribution_identity() {
  # No grep -q: it stops reading at the first match, and if `security` is still writing then,
  # pipefail reports a certificate that is there as missing.
  if ! security find-identity -v -p codesigning "$KEYCHAIN" | grep "Apple Distribution" >/dev/null; then
    echo "No valid Apple Distribution certificate: it may have expired." >&2
    echo "Renew it with scripts/release/setup-signing-secrets.sh." >&2
    exit 1
  fi
}

install_profile() {
  local uuid
  printf '%s' "$APP_STORE_PROFILE_BASE64" | base64 --decode > "$PROFILE"
  uuid="$(security cms -D -i "$PROFILE" 2>/dev/null | plutil -extract UUID raw -)"
  mkdir -p "$PROFILES_DIR"
  mv "$PROFILE" "$PROFILES_DIR/$uuid.mobileprovision"
}

create_keychain
import_certificate
put_keychain_first_in_search_list
require_valid_distribution_identity
install_profile
echo "Signing is installed: Apple Distribution certificate and the App Store profile."
