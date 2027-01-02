#!/usr/bin/env bash
# Checks supabase/migrations against the Android repo's: every Android migration is here byte for byte,
# and every other file here is listed in supabase/ios-first-migrations.txt (written here first, for
# Android to copy). Reads the Android clone (never fetches or writes to it); skips with exit 0 when the
# clone isn't there, fails when it is there and anything differs.
#
# Usage: scripts/check-migrations.sh
#   BGT_ANDROID_REPO  the Android clone (default: android/Babe-get-this next to this repo's main checkout)
#   BGT_ANDROID_REF   the ref to compare with (default: origin/feat/got-this, until it merges into main)
set -euo pipefail
ROOT="$(git rev-parse --show-toplevel)"
COMMON="$(cd "$(git rev-parse --git-common-dir)" && pwd)"
ANDROID="${BGT_ANDROID_REPO:-$(dirname "$(dirname "$COMMON")")/android/Babe-get-this}"
REF="${BGT_ANDROID_REF:-origin/feat/got-this}"
DIR="supabase/migrations"
IOS_FIRST_LIST="supabase/ios-first-migrations.txt"

if ! git -C "$ANDROID" rev-parse --git-dir >/dev/null 2>&1; then
  echo "MIGRATIONS SKIPPED: no Android clone at $ANDROID (set BGT_ANDROID_REPO)"
  exit 0
fi
if ! git -C "$ANDROID" rev-parse --verify --quiet "$REF^{commit}" >/dev/null; then
  echo "MIGRATIONS FAIL: $REF not found in $ANDROID (set BGT_ANDROID_REF)"
  exit 1
fi

theirs="$(git -C "$ANDROID" ls-tree --name-only "$REF" "$DIR/" | sed "s|^$DIR/||" | sort)"
ours="$(cd "$ROOT/$DIR" && ls | sort)"
ios_first="$(grep -vE '^[[:space:]]*(#|$)' "$ROOT/$IOS_FIRST_LIST" 2>/dev/null | sort || true)"
expected="$(printf '%s\n%s\n' "$theirs" "$ios_first" | grep -v '^$' | sort -u)"

already_in_android="$(comm -12 <(echo "$theirs") <(echo "$ios_first"))"
if [ -n "$already_in_android" ]; then
  echo "MIGRATIONS FAIL: $REF has it now, so take $(paste -sd' ' - <<< "$already_in_android") out of $IOS_FIRST_LIST"
  exit 1
fi

if [ "$expected" != "$ours" ]; then
  echo "MIGRATIONS FAIL: file names differ from $REF plus $IOS_FIRST_LIST"
  diff <(echo "$ours") <(echo "$expected") | sed 's/^</  only here:    /; s/^>/  missing here: /' | grep -v '^[0-9-]' || true
  exit 1
fi

shared_number="$(sed 's/_.*//' <<< "$ours" | uniq -d)"
if [ -n "$shared_number" ]; then
  echo "MIGRATIONS FAIL: two migrations have the number $shared_number: renumber the iOS one"
  exit 1
fi

failed=0
while IFS= read -r f; do
  if ! git -C "$ANDROID" show "$REF:$DIR/$f" | cmp -s - "$ROOT/$DIR/$f"; then
    echo "MIGRATIONS FAIL: $DIR/$f differs from $REF"
    failed=1
  fi
done <<< "$theirs"
[ "$failed" -eq 0 ] || exit 1
echo "MIGRATIONS MATCH: $(echo "$theirs" | wc -l | tr -d ' ') files identical to $REF ($(git -C "$ANDROID" rev-parse --short "$REF"))"
[ -z "$ios_first" ] || echo "  waiting for Android: $(paste -sd' ' - <<< "$ios_first")"
