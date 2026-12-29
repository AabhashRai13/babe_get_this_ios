#!/usr/bin/env bash
# Xcode Cloud runs this right after cloning, before it resolves packages or builds.
# See docs/XCODE_CLOUD.md.
set -euo pipefail
cd "$(dirname "$0")"

./check-committed-project.sh
if [ "${CI_XCODEBUILD_ACTION:-}" = "archive" ]; then
  ./write-production-settings.sh
elif [ -n "${CI_PULL_REQUEST_NUMBER:-}" ]; then
  ./refuse-production-settings.sh
  for test in "$CI_PRIMARY_REPOSITORY_PATH"/scripts/tests/*.test.sh; do "$test"; done
fi
