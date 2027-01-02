#!/usr/bin/env bash
# Build and test on one simulator. Prints only errors, failing tests and the summary.
# At most BGT_BUILD_SLOTS (default 2) xcodebuild runs at once, machine-wide.
#
# Usage: scripts/verify.sh <simulator-name>[,OS=<version>] [extra xcodebuild args...]
# Without an OS, xcodebuild takes the newest runtime that has a simulator of that name.
# Writes build/results/<stamp>.{log,xcresult} and build/results/latest.json. Exit 0 = all tests passed.
set -uo pipefail
SIM="${1:?usage: scripts/verify.sh <simulator-name>}"; shift
ROOT="$(git rev-parse --show-toplevel)"
COMMON="$(cd "$(git rev-parse --git-common-dir)" && pwd)"
STATE="${BGT_STATE_DIR:-$(dirname "$(dirname "$COMMON")")/ios-night/_state}"
LOCKS="$STATE/locks"; SLOTS="${BGT_BUILD_SLOTS:-2}"
STAMP="$(date +%Y%m%d-%H%M%S)-$$"
OUT="$ROOT/build/results"; mkdir -p "$OUT" "$LOCKS"

SLOT=""
release() { [ -n "$SLOT" ] && rm -rf "$SLOT"; }
trap release EXIT INT TERM
while [ -z "$SLOT" ]; do
  for i in $(seq 1 "$SLOTS"); do
    d="$LOCKS/slot-$i"
    if mkdir "$d" 2>/dev/null; then echo "$$" > "$d/pid"; SLOT="$d"; break; fi
    pid="$(cat "$d/pid" 2>/dev/null || true)"
    if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then rm -rf "$d"; fi        # owner died
    if [ -z "$pid" ] && [ -n "$(find "$d" -maxdepth 0 -mmin +10 2>/dev/null)" ]; then rm -rf "$d"; fi  # half-made lock
  done
  [ -z "$SLOT" ] && sleep 5
done

cd "$ROOT"
scripts/generate-project.sh >/dev/null || { echo "VERIFY FAIL: scripts/generate-project.sh"; exit 2; }

LOG="$OUT/$STAMP.log"
xcodebuild test -project BabeGetThis.xcodeproj -scheme BabeGetThis-Dev \
  -destination "platform=iOS Simulator,name=$SIM" \
  -derivedDataPath build/DerivedData -resultBundlePath "$OUT/$STAMP.xcresult" \
  -clonedSourcePackagesDirPath "$STATE/spm" -disableAutomaticPackageResolution -skipPackageUpdates \
  "$@" >"$LOG" 2>&1
RC=$?

grep -E "error: |: error:" "$LOG" | sort -u | head -40
grep -E "Test Case .* failed|XCTAssert.* failed|: error: -\[" "$LOG" | sort -u | head -40
BUNDLE_TOTALS="$(grep -A1 -E "Test Suite '.*\.xctest' (passed|failed)" "$LOG")"
total_of() { sed -nE "s/.*[^0-9]([0-9]+) $1.*/\1/p" <<<"$BUNDLE_TOTALS" | paste -sd+ - | bc; }
EXECUTED="$(total_of 'tests?, with')"
FAILURES="$(total_of 'failures?')"
printf '{"rc":%d,"executed":%s,"failures":%s,"log":"%s","xcresult":"%s"}\n' \
  "$RC" "${EXECUTED:-0}" "${FAILURES:-0}" "$LOG" "$OUT/$STAMP.xcresult" > "$OUT/latest.json"
if [ "$RC" -eq 0 ] && [ "${FAILURES:-1}" = "0" ] && [ "${EXECUTED:-0}" -gt 0 ]; then
  echo "VERIFY PASS: ${EXECUTED} tests, 0 failures"
  exit 0
fi
echo "VERIFY FAIL: rc=$RC, ${EXECUTED:-0} tests, ${FAILURES:-0} failures (full log: $LOG)"
exit 1
