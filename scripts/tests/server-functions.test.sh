#!/usr/bin/env bash
# Runs the tests of supabase/functions/, with a made-up key and a fake Apple. Contacts nothing.
# Skips with exit 0 where Node is missing or too old to run TypeScript (Xcode Cloud has none).
#
# Usage: scripts/tests/server-functions.test.sh   (exit 0 = all cases passed or skipped)
set -uo pipefail
cd "$(dirname "$0")/../.."

if ! node -e 'process.exit(process.features.typescript ? 0 : 1)' 2>/dev/null; then
  echo "SERVER FUNCTIONS SKIPPED: needs Node 22.18 or later"
  exit 0
fi
node --test 'supabase/functions/**/*.test.ts'
