#!/usr/bin/env bash
# Fails when BabeGetThis.xcodeproj was not regenerated after project.yml or Package.resolved changed.
# Reads: CI_PRIMARY_REPOSITORY_PATH
set -euo pipefail
cd "${CI_PRIMARY_REPOSITORY_PATH:?}"
PROJECT="BabeGetThis.xcodeproj"

if ! shasum -a 256 --check --status "$PROJECT/generated-from.sha256" \
  || ! cmp -s Package.resolved "$PROJECT/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"; then
  echo "PROJECT FAIL: $PROJECT is out of date. Run scripts/generate-project.sh and commit the result." >&2
  exit 1
fi
echo "PROJECT PASS: $PROJECT matches project.yml and Package.resolved"
