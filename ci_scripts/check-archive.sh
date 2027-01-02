#!/usr/bin/env bash
# Fails when a production setting did not reach the archived app.
# Reads: CI_ARCHIVE_PATH
set -euo pipefail
INFO_PLIST="${CI_ARCHIVE_PATH:?}/Products/Applications/BabeGetThis.app/Info.plist"
# Empty, each of these switches something off in production without any error.
REQUIRED_APP_SETTINGS=(
  BGTSupabaseAnonKey
  GIDClientID CFBundleURLTypes:0:CFBundleURLSchemes:0
  BGTFirebaseGoogleAppID BGTFirebaseGCMSenderID BGTFirebaseAPIKey BGTFirebaseProjectID
)
# The app stops at launch on an address without a host, which is what an xcconfig file leaves of one
# whose `//` was read as a comment.
ADDRESSES=(BGTSupabaseURL BGTApiBaseURL)
HTTPS_ADDRESS='^https://[A-Za-z0-9.-]+(:[0-9]+)?(/.*)?$'

app_setting() { /usr/libexec/PlistBuddy -c "Print :$1" "$INFO_PLIST" 2>/dev/null || true; }
fail() { echo "ARCHIVE FAIL: $1" >&2; exit 1; }

[ "$(app_setting BGTEnvironment)" = "prod" ] || fail "this is not a production build"
[ "$(app_setting CFBundleIdentifier)" = "com.babegetthis.ios" ] || fail "the bundle id is not com.babegetthis.ios"
for setting in "${REQUIRED_APP_SETTINGS[@]}"; do
  [ -n "$(app_setting "$setting")" ] || fail "$setting is empty in the archived app"
done
for setting in "${ADDRESSES[@]}"; do
  [[ "$(app_setting "$setting")" =~ $HTTPS_ADDRESS ]] || fail "$setting is not an https address"
done
echo "ARCHIVE PASS: a production build with all its settings"
