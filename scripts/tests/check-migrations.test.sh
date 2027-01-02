#!/usr/bin/env bash
# Tests scripts/check-migrations.sh against throwaway git repos: a fake Android clone and a fake iOS
# checkout. Touches nothing outside a temp directory.
#
# Usage: scripts/tests/check-migrations.test.sh   (exit 0 = all cases passed)
set -uo pipefail
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/check-migrations.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAILS=0
DIR="supabase/migrations"
ANDROID="$TMP/android"; IOS="$TMP/ios"
IOS_FIRST="$IOS/supabase/ios-first-migrations.txt"

git_q() { git -c user.name=test -c user.email=test@example.com "$@" >/dev/null 2>&1 || { echo "setup failed: git $*"; exit 2; }; }
commit_android() { git_q -C "$ANDROID" add -A; git_q -C "$ANDROID" commit -m android; }
run() { (cd "$IOS" && BGT_ANDROID_REPO="$1" BGT_ANDROID_REF="$2" bash "$SCRIPT" 2>&1); }
expect() { # name, expected exit code, expected text, actual exit code, output
  if [ "$4" = "$2" ] && grep -qF -- "$3" <<< "$5"; then echo "ok   - $1"
  else echo "FAIL - $1 (exit $4, wanted $2 and \"$3\")"; sed 's/^/       /' <<< "$5"; FAILS=$((FAILS+1)); fi
}

mkdir -p "$ANDROID/$DIR" "$IOS/$DIR"
echo "create table a ();" | tee "$ANDROID/$DIR/001_a.sql" > "$IOS/$DIR/001_a.sql"
echo "create table b ();" | tee "$ANDROID/$DIR/002_b.sql" > "$IOS/$DIR/002_b.sql"
git_q -C "$ANDROID" init -b main; commit_android
git_q -C "$IOS" init -b main

out=$(run "$ANDROID" main); expect "identical migrations match" 0 "MIGRATIONS MATCH: 2 files" $? "$out"
out=$(run "$TMP/nowhere" main); expect "no Android clone skips" 0 "MIGRATIONS SKIPPED" $? "$out"

echo "create table c ();" > "$IOS/$DIR/003_c.sql"
out=$(run "$ANDROID" main); expect "an unlisted extra migration fails" 1 "003_c.sql" $? "$out"

printf '# comment\n003_c.sql\n' > "$IOS_FIRST"
out=$(run "$ANDROID" main); code=$?
expect "a listed iOS-first migration passes" 0 "MIGRATIONS MATCH: 2 files" $code "$out"
expect "and is named as waiting for Android" 0 "waiting for Android: 003_c.sql" $code "$out"

echo "create table other ();" > "$ANDROID/$DIR/003_other.sql"; commit_android
cp "$ANDROID/$DIR/003_other.sql" "$IOS/$DIR/"
out=$(run "$ANDROID" main); expect "Android taking the same number fails" 1 "have the number 003" $? "$out"
rm "$IOS/$DIR/003_other.sql"

git_q -C "$ANDROID" rm "$DIR/003_other.sql"
cp "$IOS/$DIR/003_c.sql" "$ANDROID/$DIR/003_c.sql"; commit_android
out=$(run "$ANDROID" main); expect "a migration Android now has must leave the list" 1 "take 003_c.sql out of" $? "$out"

echo "# none" > "$IOS_FIRST"
out=$(run "$ANDROID" main); expect "after that it is checked like the others" 0 "MIGRATIONS MATCH: 3 files" $? "$out"

echo "-- edited" >> "$IOS/$DIR/003_c.sql"
out=$(run "$ANDROID" main); expect "changed contents fail" 1 "003_c.sql differs" $? "$out"

printf '009_gone.sql\n' > "$IOS_FIRST"
out=$(run "$ANDROID" main); expect "a listed file that does not exist fails" 1 "009_gone.sql" $? "$out"

[ "$FAILS" -eq 0 ] && echo "ALL PASSED" || { echo "$FAILS FAILED"; exit 1; }
