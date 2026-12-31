#!/usr/bin/env bash
# Installs XcodeGen on a CI runner: one fixed release, checked against its hash, because the
# project it generates is the one that gets signed for the App Store. Keep VERSION equal to the
# XcodeGen on the owner's Mac (`xcodegen --version`), where release builds are rehearsed.
#
# Reads: RUNNER_TEMP, GITHUB_PATH
set -euo pipefail
: "${RUNNER_TEMP:?}" "${GITHUB_PATH:?}"
VERSION="2.46.0"
SHA256="4d9e34b62172d645eed6457cac13fc222569974098ef4ee9c3368bedf0196806"
ARCHIVE="$RUNNER_TEMP/xcodegen.zip"

curl --fail --silent --show-error --location --output "$ARCHIVE" \
  "https://github.com/yonaskolb/XcodeGen/releases/download/$VERSION/xcodegen.zip"
echo "$SHA256  $ARCHIVE" | shasum --algorithm 256 --check --quiet
unzip -q "$ARCHIVE" -d "$RUNNER_TEMP"
echo "$RUNNER_TEMP/xcodegen/bin" >> "$GITHUB_PATH"
echo "XcodeGen $VERSION is installed."
