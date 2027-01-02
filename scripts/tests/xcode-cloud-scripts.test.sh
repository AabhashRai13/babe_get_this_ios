#!/usr/bin/env bash
# Tests ci_scripts/ the way Xcode Cloud runs it, on made-up settings, a throwaway repository folder
# and a fake archive. Contacts nothing.
#
# Usage: scripts/tests/xcode-cloud-scripts.test.sh   (exit 0 = all cases passed)
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAILS=0
REPO="$TMP/repo"; ARCHIVE="$TMP/BabeGetThis.xcarchive"; DERIVED="$TMP/DerivedData"
SETTINGS_FILE="$REPO/Config/Secrets.xcconfig"
PLIST="$ARCHIVE/Products/Applications/BabeGetThis.app/Info.plist"
SECRET_KEY="AIzaMadeUpKeyThatMustNotBePrinted"
VALID_SETTINGS=(
  "PROD_SUPABASE_URL=https://example.supabase.co"
  "PROD_SUPABASE_ANON_KEY=made.up-key_1"
  "PROD_GOOGLE_IOS_CLIENT_ID=123-abc.apps.googleusercontent.com"
  "PROD_GOOGLE_REVERSED_CLIENT_ID=com.googleusercontent.apps.123-abc"
  "PROD_FIREBASE_GOOGLE_APP_ID=1:123:ios:0a1b2c"
  "PROD_FIREBASE_GCM_SENDER_ID=123"
  "PROD_FIREBASE_API_KEY=$SECRET_KEY"
  "PROD_FIREBASE_PROJECT_ID=example-prod"
)

expect() { # name, expected exit code, expected text, actual exit code, output
  if [ "$4" = "$2" ] && grep -qF -- "$3" <<<"$5"; then echo "ok   - $1"
  else echo "FAIL - $1 (exit $4, wanted $2 and \"$3\")"; sed 's/^/       /' <<<"$5"; FAILS=$((FAILS+1)); fi
}

run() { # script, NAME=value...
  local script="$1"; shift
  env -i PATH="$PATH" HOME="$HOME" CI_PRIMARY_REPOSITORY_PATH="$REPO" CI_ARCHIVE_PATH="$ARCHIVE" \
    CI_DERIVED_DATA_PATH="$DERIVED" "$@" "$ROOT/ci_scripts/$script" 2>&1
}

make_repository() {
  mkdir -p "$REPO/Config" "$REPO/scripts/tests"
  cp -R "$ROOT/BabeGetThis.xcodeproj" "$ROOT/project.yml" "$ROOT/Package.resolved" "$REPO/"
}

make_archive() {
  mkdir -p "$(dirname "$PLIST")" "$ARCHIVE/dSYMs/BabeGetThis.app.dSYM"
  plutil -create xml1 "$PLIST"
  local key
  for key in BGTSupabaseURL BGTSupabaseAnonKey GIDClientID BGTFirebaseGoogleAppID \
             BGTFirebaseGCMSenderID BGTFirebaseAPIKey BGTFirebaseProjectID; do
    plutil -insert "$key" -string filled-in "$PLIST"
  done
  plutil -replace BGTSupabaseURL -string https://example.supabase.co "$PLIST"
  plutil -insert BGTApiBaseURL -string https://api.example.com/ "$PLIST"
  plutil -insert BGTEnvironment -string prod "$PLIST"
  plutil -insert CFBundleIdentifier -string com.babegetthis.ios "$PLIST"
  plutil -insert CFBundleURLTypes -json '[{"CFBundleURLSchemes": ["filled-in"]}]' "$PLIST"
}

make_symbol_uploader() {
  local uploader="$DERIVED/SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/upload-symbols"
  mkdir -p "$(dirname "$uploader")"
  printf '#!/bin/bash\necho "uploader called with $*"\n' > "$uploader"
  chmod +x "$uploader"
}

make_repository; make_archive; make_symbol_uploader

out="$(run ci_post_clone.sh)"; expect "an up-to-date project passes without any settings" 0 "PROJECT PASS" $? "$out"

echo "# changed" >> "$REPO/project.yml"
out="$(run ci_post_clone.sh)"; expect "a changed project.yml needs a new project" 1 "PROJECT FAIL" $? "$out"
cp "$ROOT/project.yml" "$REPO/"

echo " " >> "$REPO/Package.resolved"
out="$(run ci_post_clone.sh)"; expect "changed packages need a new project" 1 "PROJECT FAIL" $? "$out"
cp "$ROOT/Package.resolved" "$REPO/"

out="$(run ci_post_clone.sh CI_PULL_REQUEST_NUMBER=7 "${VALID_SETTINGS[@]}")"
expect "a pull request must not have production settings" 1 "PROD_FIREBASE_API_KEY" $? "$out"
grep -qF "$SECRET_KEY" <<<"$out"; expect "refusing them prints no value" 1 "" $? ""

printf '#!/bin/bash\necho "script test ran"\n' > "$REPO/scripts/tests/a.test.sh"; chmod +x "$REPO/scripts/tests/a.test.sh"
out="$(run ci_post_clone.sh CI_PULL_REQUEST_NUMBER=7)"
expect "a pull request runs the script tests" 0 "script test ran" $? "$out"

out="$(run ci_post_clone.sh CI_XCODEBUILD_ACTION=archive)"
expect "an archive without settings fails before the build" 1 "PROD_FIREBASE_GOOGLE_APP_ID is missing" $? "$out"
expect "and names every missing setting" 1 "PROD_SUPABASE_URL is missing" 1 "$out"

out="$(run ci_pre_xcodebuild.sh CI_XCODEBUILD_ACTION=archive "${VALID_SETTINGS[@]}")"
expect "an archive with valid settings writes them" 0 "SETTINGS PASS: 8" $? "$out"
grep -qF "$SECRET_KEY" <<<"$out"; expect "writing them prints no value" 1 "" $? ""
out="$(cat "$SETTINGS_FILE")"
expect "the address survives the xcconfig comment rule" 0 'PROD_SUPABASE_URL = https:/$()/example.supabase.co' 0 "$out"

out="$(run ci_pre_xcodebuild.sh CI_XCODEBUILD_ACTION=archive "${VALID_SETTINGS[@]}" 'PROD_SUPABASE_URL=https:/$()/example.supabase.co')"
expect "an address already in xcconfig form is accepted" 0 "SETTINGS PASS" $? "$out"

out="$(run ci_pre_xcodebuild.sh CI_XCODEBUILD_ACTION=archive "${VALID_SETTINGS[@]}" PROD_FIREBASE_GOOGLE_APP_ID=1:123:android:0a1b2c)"
expect "an Android Firebase app is refused" 1 "PROD_FIREBASE_GOOGLE_APP_ID is not the id of an iOS Firebase app" $? "$out"

out="$(run ci_pre_xcodebuild.sh CI_XCODEBUILD_ACTION=archive "${VALID_SETTINGS[@]}" PROD_FIREBASE_GCM_SENDER_ID=999)"
expect "values from two Firebase projects are refused" 1 "different Firebase projects" $? "$out"

out="$(run ci_pre_xcodebuild.sh CI_XCODEBUILD_ACTION=archive "${VALID_SETTINGS[@]}" PROD_GOOGLE_REVERSED_CLIENT_ID=com.googleusercontent.apps.9-z)"
expect "a reversed id of another client is refused" 1 "PROD_GOOGLE_IOS_CLIENT_ID reversed" $? "$out"

out="$(run ci_pre_xcodebuild.sh CI_XCODEBUILD_ACTION=build-for-testing)"
expect "a test build needs no settings" 0 "" $? "$out"

out="$(run ci_post_xcodebuild.sh CI_XCODEBUILD_ACTION=archive CI_XCODEBUILD_EXIT_CODE=0 "${VALID_SETTINGS[@]}")"
expect "a good archive sends its symbols" 0 "uploader called with --app-id 1:123:ios:0a1b2c --platform ios -- $ARCHIVE/dSYMs" $? "$out"

out="$(run ci_post_xcodebuild.sh CI_XCODEBUILD_ACTION=archive CI_XCODEBUILD_EXIT_CODE=65)"
expect "a failed archive is left alone" 0 "" $? "$out"

for address in "https:" "https://" "http://example.supabase.co" "example.supabase.co" '$(PROD_SUPABASE_URL)'; do
  plutil -replace BGTSupabaseURL -string "$address" "$PLIST"
  out="$(run check-archive.sh)"; expect "the server address '$address' is refused" 1 "BGTSupabaseURL is not an https address" $? "$out"
done
plutil -replace BGTSupabaseURL -string https://example.supabase.co "$PLIST"

plutil -replace BGTApiBaseURL -string "https:" "$PLIST"
out="$(run check-archive.sh)"; expect "so is a cut-off voice address" 1 "BGTApiBaseURL is not an https address" $? "$out"
plutil -replace BGTApiBaseURL -string https://api.example.com/ "$PLIST"

plutil -replace BGTFirebaseAPIKey -string "" "$PLIST"
out="$(run ci_post_xcodebuild.sh CI_XCODEBUILD_ACTION=archive CI_XCODEBUILD_EXIT_CODE=0 "${VALID_SETTINGS[@]}")"
expect "an archive that lost a setting fails" 1 "BGTFirebaseAPIKey is empty" $? "$out"

[ "$FAILS" -eq 0 ] && echo "ALL PASSED" || echo "$FAILS FAILED"
[ "$FAILS" -eq 0 ]
