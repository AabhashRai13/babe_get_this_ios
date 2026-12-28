#!/usr/bin/env bash
# Run on the owner's Mac, about once a year. Creates the Apple Distribution certificate and the
# App Store profile for com.babegetthis.ios, then stores them, the pipeline's App Store Connect API
# key and the production settings as secrets of this repo's GitHub environment "testflight".
# Prints names and dates, never values. Needs `gh` signed in with admin rights on the repo.
#
# Two API keys of the same team, each an AuthKey_<key id>.p8 file under that name:
# Reads: ASC_KEY_PATH, ASC_KEY_ID (creates and revokes certificates; it stays on this Mac)
#        ASC_UPLOAD_KEY_PATH, ASC_UPLOAD_KEY_ID (role Developer: all the pipeline gets, to upload builds)
#        ASC_ISSUER_ID
#        SECRETS_XCCONFIG_PATH (default Config/Secrets.xcconfig)
#        KEEP_SIGNING_FILES_IN (optional folder that also gets the .p12, its password and the
#        profile, to rehearse a release on this Mac; delete it afterwards)
set -euo pipefail
: "${ASC_KEY_PATH:?}" "${ASC_KEY_ID:?}" "${ASC_UPLOAD_KEY_PATH:?}" "${ASC_UPLOAD_KEY_ID:?}" "${ASC_ISSUER_ID:?}"
SECRETS_XCCONFIG_PATH="${SECRETS_XCCONFIG_PATH:-Config/Secrets.xcconfig}"

BUNDLE_ID="com.babegetthis.ios"
PROFILE_NAME="Babe Get This App Store"
ENVIRONMENT="testflight"
REFS_ALLOWED_TO_RELEASE=("branch:development")
API="https://api.appstoreconnect.apple.com/v1"
# LibreSSL writes the .p12 format the macOS keychain imports; Homebrew's OpenSSL 3 does not by default.
OPENSSL=/usr/bin/openssl

umask 077
WORK="$(mktemp -d)"
CERTIFICATE_ID=""
CERTIFICATE_KEY_IS_ON_GITHUB=""

# A certificate whose key never reached GitHub is useless and would block the next run.
clean_up() {
  if [ -n "$CERTIFICATE_ID" ] && [ -z "$CERTIFICATE_KEY_IS_ON_GITHUB" ]; then
    if asc DELETE "certificates/$CERTIFICATE_ID" >/dev/null; then
      echo "Revoked the new certificate, because the setup did not finish." >&2
    else
      echo "Could not revoke the new certificate. Revoke it at" >&2
      echo "developer.apple.com/account/resources/certificates before running this again." >&2
    fi
  fi
  rm -rf "$WORK"
}
trap clean_up EXIT

fail() { echo "SETUP FAIL: $1" >&2; exit 1; }

require_key_file() {
  local variable="$1" path="$2" key_id="$3"
  [ "$(basename "$path")" = "AuthKey_$key_id.p8" ] && [ -f "$path" ] \
    || fail "$variable must be an existing file named AuthKey_$key_id.p8"
}

check_inputs() {
  require_key_file ASC_KEY_PATH "$ASC_KEY_PATH" "$ASC_KEY_ID"
  require_key_file ASC_UPLOAD_KEY_PATH "$ASC_UPLOAD_KEY_PATH" "$ASC_UPLOAD_KEY_ID"
  [ -f "$SECRETS_XCCONFIG_PATH" ] || fail "$SECRETS_XCCONFIG_PATH is missing"
  production_settings >/dev/null || fail "$SECRETS_XCCONFIG_PATH has no PROD_* lines"
  [ -z "${KEEP_SIGNING_FILES_IN:-}" ] || mkdir -p "$KEEP_SIGNING_FILES_IN" \
    || fail "cannot create the folder $KEEP_SIGNING_FILES_IN"
  REPO="$(gh repo view --json nameWithOwner --jq .nameWithOwner)" || fail "gh cannot see this repo"
}

sign_in_to_app_store_connect() {
  TOKEN="$(API_PRIVATE_KEYS_DIR="$(dirname "$ASC_KEY_PATH")" xcrun altool --generate-jwt \
    --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID" 2>&1 \
    | grep -oE 'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+' | head -1 || true)"
  [ -n "$TOKEN" ] || fail "could not make an App Store Connect token from the API key"
}

# asc METHOD PATH [JSON_FILE]: the token goes through a config on stdin, so it never shows in `ps`.
asc() {
  local body=()
  [ -n "${3:-}" ] && body=(--data "@$3")
  printf 'header = "Authorization: Bearer %s"\n' "$TOKEN" | curl --silent --show-error --fail-with-body \
    --config - --request "$1" --header "Content-Type: application/json" \
    ${body[@]+"${body[@]}"} "$API/$2"
}

stop_if_a_distribution_certificate_exists() {
  local unexpired
  unexpired="$(asc GET "certificates?filter%5BcertificateType%5D=DISTRIBUTION,IOS_DISTRIBUTION&limit=200" \
    | jq -r '.data[] | select(.attributes.expirationDate > (now | todate)) | .attributes.expirationDate[:10]')"
  [ -z "$unexpired" ] || fail "An Apple Distribution certificate already exists (expires $unexpired).
Its private key lives only in the GitHub secret. To replace it, revoke it at
developer.apple.com/account/resources/certificates and run this again."
}

create_certificate() {
  $OPENSSL genrsa -out "$WORK/key.pem" 2048 2>/dev/null
  $OPENSSL req -new -key "$WORK/key.pem" -subj "/CN=Babe Get This CI" -out "$WORK/request.csr"
  jq -n --rawfile csr "$WORK/request.csr" \
    '{data: {type: "certificates", attributes: {certificateType: "DISTRIBUTION", csrContent: $csr}}}' \
    > "$WORK/certificate-request.json"
  asc POST certificates "$WORK/certificate-request.json" > "$WORK/certificate.json"
  CERTIFICATE_ID="$(jq -r .data.id "$WORK/certificate.json")"
  CERTIFICATE_EXPIRES="$(jq -r '.data.attributes.expirationDate[:10]' "$WORK/certificate.json")"
  jq -r .data.attributes.certificateContent "$WORK/certificate.json" | base64 --decode > "$WORK/certificate.cer"
}

package_certificate_with_its_key() {
  $OPENSSL rand -base64 24 > "$WORK/p12-password"
  $OPENSSL x509 -inform DER -in "$WORK/certificate.cer" -out "$WORK/certificate.pem"
  $OPENSSL pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/certificate.pem" \
    -name "Apple Distribution" -passout "file:$WORK/p12-password" -out "$WORK/distribution.p12"
}

create_profile() {
  local bundle_resource stale_profiles stale
  bundle_resource="$(asc GET "bundleIds?filter%5Bidentifier%5D=$BUNDLE_ID" \
    | jq -r --arg id "$BUNDLE_ID" '.data[] | select(.attributes.identifier == $id) | .id')"
  [ -n "$bundle_resource" ] || fail "App ID $BUNDLE_ID is not registered on this team"

  stale_profiles="$(asc GET "profiles?limit=200" \
    | jq -r --arg name "$PROFILE_NAME" '.data[] | select(.attributes.name == $name) | .id')"
  for stale in $stale_profiles; do
    asc DELETE "profiles/$stale" >/dev/null
  done

  jq -n --arg name "$PROFILE_NAME" --arg bundle "$bundle_resource" --arg certificate "$CERTIFICATE_ID" \
    '{data: {type: "profiles",
             attributes: {name: $name, profileType: "IOS_APP_STORE"},
             relationships: {bundleId: {data: {type: "bundleIds", id: $bundle}},
                             certificates: {data: [{type: "certificates", id: $certificate}]}}}}' \
    > "$WORK/profile-request.json"
  asc POST profiles "$WORK/profile-request.json" \
    | jq -r .data.attributes.profileContent | base64 --decode > "$WORK/app-store.mobileprovision"
}

create_github_environment() {
  local policies="repos/$REPO/environments/$ENVIRONMENT/deployment-branch-policies" existing ref
  echo '{"deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}' \
    | gh api --method PUT "repos/$REPO/environments/$ENVIRONMENT" --input - >/dev/null
  existing="$(gh api "$policies" --jq '.branch_policies[] | "\(.type):\(.name)"')"
  for ref in "${REFS_ALLOWED_TO_RELEASE[@]}"; do
    grep -qxF "$ref" <<<"$existing" && continue
    gh api --method POST "$policies" -f "type=${ref%%:*}" -f "name=${ref#*:}" >/dev/null
  done
}

set_secret() { gh secret set "$1" --env "$ENVIRONMENT" --repo "$REPO" >/dev/null; }

production_settings() { grep -E '^(PROD_[A-Z_]+|APP_STORE_ID)[[:space:]]*=' "$SECRETS_XCCONFIG_PATH"; }

# The certificate goes last: once its key is on GitHub, clean_up must not revoke it any more.
set_github_secrets() {
  set_secret ASC_API_KEY_P8 < "$ASC_UPLOAD_KEY_PATH"
  printf '%s' "$ASC_UPLOAD_KEY_ID" | set_secret ASC_KEY_ID
  printf '%s' "$ASC_ISSUER_ID" | set_secret ASC_ISSUER_ID
  production_settings | set_secret PROD_SECRETS_XCCONFIG
  base64 -i "$WORK/app-store.mobileprovision" | set_secret APP_STORE_PROFILE_BASE64
  tr -d '\n' < "$WORK/p12-password" | set_secret DISTRIBUTION_CERTIFICATE_PASSWORD
  base64 -i "$WORK/distribution.p12" | set_secret DISTRIBUTION_CERTIFICATE_P12_BASE64
  CERTIFICATE_KEY_IS_ON_GITHUB=yes
}

keep_signing_files_if_asked() {
  [ -n "${KEEP_SIGNING_FILES_IN:-}" ] || return 0
  cp "$WORK/distribution.p12" "$WORK/p12-password" "$WORK/app-store.mobileprovision" "$KEEP_SIGNING_FILES_IN/" \
    || echo "The secrets are set, but the signing files could not be copied to $KEEP_SIGNING_FILES_IN." >&2
}

check_inputs
sign_in_to_app_store_connect
stop_if_a_distribution_certificate_exists
create_github_environment
create_certificate
package_certificate_with_its_key
create_profile
set_github_secrets
keep_signing_files_if_asked

echo "SETUP PASS for $REPO, environment $ENVIRONMENT"
echo "  Apple Distribution certificate and profile \"$PROFILE_NAME\" expire on $CERTIFICATE_EXPIRES: run this again then."
gh secret list --env "$ENVIRONMENT" --repo "$REPO" --json name --jq '.[] | "  secret \(.name)"'
