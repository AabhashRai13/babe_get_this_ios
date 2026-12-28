#!/usr/bin/env bash
# Archives the Prod build with distribution signing and exports build/release/BabeGetThis.ipa.
# Needs the certificate and profile installed (CI: scripts/release/install-signing.sh) and
# Config/Secrets.xcconfig with the PROD_* values.
#
# Reads: BUILD_NUMBER (one to three numbers joined by periods, such as 41.1).
#        The version is MARKETING_VERSION in project.yml.
set -uo pipefail
ROOT="$(git rev-parse --show-toplevel)"; cd "$ROOT"
OUT="build/release"
ARCHIVE="$OUT/BabeGetThis.xcarchive"
# Empty, each of these switches something off in production without any error: the backend,
# Google sign-in (the client id and its URL scheme), analytics and crash reports.
REQUIRED_APP_SETTINGS=(
  BGTSupabaseURL BGTSupabaseAnonKey
  GIDClientID CFBundleURLTypes:0:CFBundleURLSchemes:0
  BGTFirebaseGoogleAppID BGTFirebaseGCMSenderID BGTFirebaseAPIKey BGTFirebaseProjectID
)

fail() { echo "BUILD IPA FAIL: $1" >&2; exit "${2:-1}"; }

check_inputs() {
  [[ "${BUILD_NUMBER:-}" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] \
    || fail "BUILD_NUMBER must be one to three numbers joined by periods" 2
}

generate_project() {
  xcodegen generate --spec project.release.yml --quiet >/dev/null || fail "xcodegen"
  local resolved="BabeGetThis.xcodeproj/project.xcworkspace/xcshareddata/swiftpm"
  mkdir -p "$resolved" && cp Package.resolved "$resolved/Package.resolved"
}

run_logged() {
  local log="$1"; shift
  "$@" >"$log" 2>&1 && return 0
  grep -E "error: |: error:" "$log" | sort -u | head -40
  tail -40 "$log"
  fail "see $log"
}

archive() {
  run_logged "$OUT/archive.log" xcodebuild archive \
    -project BabeGetThis.xcodeproj -scheme BabeGetThis-Prod -configuration Prod \
    -destination "generic/platform=iOS" -archivePath "$ARCHIVE" \
    -derivedDataPath build/DerivedData-release -disableAutomaticPackageResolution \
    "CURRENT_PROJECT_VERSION=$BUILD_NUMBER"
}

archived_app_setting() {
  /usr/libexec/PlistBuddy -c "Print :$1" "$ARCHIVE/Products/Applications/BabeGetThis.app/Info.plist" 2>/dev/null
}

check_archive() {
  local key
  for key in "${REQUIRED_APP_SETTINGS[@]}"; do
    [ -n "$(archived_app_setting "$key")" ] \
      || fail "$key is empty in the archived app: check the PROD_* values in Config/Secrets.xcconfig"
  done
  [ "$(archived_app_setting CFBundleVersion)" = "$BUILD_NUMBER" ] \
    || fail "the archived app has build number $(archived_app_setting CFBundleVersion), not $BUILD_NUMBER"
}

export_ipa() {
  run_logged "$OUT/export.log" xcodebuild -exportArchive \
    -archivePath "$ARCHIVE" -exportPath "$OUT" \
    -exportOptionsPlist scripts/release/ExportOptions.plist
  [ -f "$OUT/BabeGetThis.ipa" ] || fail "no IPA in $OUT"
}

check_inputs
rm -rf "$OUT" && mkdir -p "$OUT"
generate_project
archive
check_archive
export_ipa
echo "BUILD IPA PASS: $OUT/BabeGetThis.ipa, version $(archived_app_setting CFBundleShortVersionString) ($BUILD_NUMBER)"
