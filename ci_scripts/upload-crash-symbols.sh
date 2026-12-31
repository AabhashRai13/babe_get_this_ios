#!/usr/bin/env bash
# Sends the archive's dSYMs to Crashlytics, which cannot show readable crash reports without them.
# Reads: CI_ARCHIVE_PATH, CI_DERIVED_DATA_PATH, PROD_FIREBASE_GOOGLE_APP_ID
set -euo pipefail
DSYMS="${CI_ARCHIVE_PATH:?}/dSYMs"
UPLOADER="${CI_DERIVED_DATA_PATH:?}/SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/upload-symbols"

[ -d "$DSYMS/BabeGetThis.app.dSYM" ] || { echo "SYMBOLS FAIL: no dSYM of the app in the archive" >&2; exit 1; }
[ -x "$UPLOADER" ] || { echo "SYMBOLS FAIL: the Firebase package has no upload-symbols at $UPLOADER" >&2; exit 1; }
"$UPLOADER" --app-id "${PROD_FIREBASE_GOOGLE_APP_ID:?}" --platform ios -- "$DSYMS"
echo "SYMBOLS PASS: Crashlytics has the symbols of this build"
