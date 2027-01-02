#!/usr/bin/env bash
# Regenerates BabeGetThis.xcodeproj, Info.plist and the entitlements from project.yml. They are
# committed, because Xcode Cloud needs a project that is always in the repository.
# Run it after changing project.yml or Package.resolved and commit what it changes.
#
# Usage: scripts/generate-project.sh
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
PROJECT="BabeGetThis.xcodeproj"
PACKAGES="$PROJECT/project.xcworkspace/xcshareddata/swiftpm"

xcodegen generate --quiet
mkdir -p "$PACKAGES"
cp Package.resolved "$PACKAGES/Package.resolved"
shasum -a 256 project.yml > "$PROJECT/generated-from.sha256"
