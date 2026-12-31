#!/usr/bin/env bash
# Fails when a production setting did not reach the archived app.
# Reads: CI_ARCHIVE_PATH
set -euo pipefail
INFO_PLIST="${CI_ARCHIVE_PATH:?}/Products/Applications/BabeGetThis.app/Info.plist"
REQUIRED_APP_SETTINGS=(
  BGTSupabaseURL BGTSupabaseAnonKey
  GIDClientID CFBundleURLTypes:0:CFBundleURLSchemes:0
  BGTFirebaseGoogleAppID BGTFirebaseGCMSenderID BGTFirebaseAPIKey BGTFirebaseProjectID
)

app_setting() { /usr/libexec/PlistBuddy -c "Print :$1" "$INFO_PLIST" 2>/dev/null || true; }
fail() { echo "ARCHIVE FAIL: $1" >&2; exit 1; }

[ "$(app_setting BGTEnvironment)" = "prod" ] || fail "this is not a production build"
[ "$(app_setting CFBundleIdentifier)" = "com.babegetthis.ios" ] || fail "the bundle id is not com.babegetthis.ios"
for setting in "${REQUIRED_APP_SETTINGS[@]}"; do
  [ -n "$(app_setting "$setting")" ] || fail "$setting is empty in the archived app"
done
echo "ARCHIVE PASS: a production build with all its settings"
