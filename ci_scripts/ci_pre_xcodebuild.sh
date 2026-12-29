#!/usr/bin/env bash
# Xcode Cloud runs this right before each xcodebuild. The post-clone script has already checked the
# production settings, to fail early; Apple does not promise that a file one script writes is still
# there later, so the archive gets them again.
set -euo pipefail
cd "$(dirname "$0")"

if [ "${CI_XCODEBUILD_ACTION:-}" = "archive" ]; then
  ./write-production-settings.sh
fi
