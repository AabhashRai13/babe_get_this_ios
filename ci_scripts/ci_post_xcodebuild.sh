#!/usr/bin/env bash
# Xcode Cloud runs this after each xcodebuild, also after one that failed. A failure here fails the
# action, so the build does not go to TestFlight.
set -euo pipefail
cd "$(dirname "$0")"

if [ "${CI_XCODEBUILD_ACTION:-}" = "archive" ] && [ "${CI_XCODEBUILD_EXIT_CODE:-1}" = "0" ]; then
  ./check-archive.sh
  ./upload-crash-symbols.sh
fi
