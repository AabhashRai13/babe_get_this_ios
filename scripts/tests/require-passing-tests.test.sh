#!/usr/bin/env bash
# Tests scripts/release/require-passing-tests.sh with a fake gh. Contacts nothing.
#
# Usage: scripts/tests/require-passing-tests.test.sh   (exit 0 = all cases passed)
set -uo pipefail
SCRIPT="$(cd "$(dirname "$0")/.." && pwd)/release/require-passing-tests.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAILS=0

cat > "$TMP/gh" <<'GH'
#!/bin/bash
echo "$*" > "$GH_CALL"
[ -n "${GH_ANSWER:-}" ] || { echo "gh: no connection" >&2; exit 1; }
echo "$GH_ANSWER"
GH
chmod +x "$TMP/gh"

run() { # what gh answers
  env -i PATH="$TMP:$PATH" GH_CALL="$TMP/call" GH_ANSWER="$1" \
    GITHUB_REPOSITORY=owner/app GITHUB_SHA=abc123 bash "$SCRIPT" 2>&1
}
expect() { # name, expected exit code, expected text, actual exit code, output
  if [ "$4" = "$2" ] && grep -qF -- "$3" <<<"$5"; then echo "ok   - $1"
  else echo "FAIL - $1 (exit $4, wanted $2 and \"$3\")"; sed 's/^/       /' <<<"$5"; FAILS=$((FAILS+1)); fi
}

out="$(run 1)"; expect "a commit with a passing run may be released" 0 "TESTS PASS" $? "$out"
expect "it asks about this commit's successful runs" 0 \
  "repos/owner/app/actions/workflows/tests.yml/runs?head_sha=abc123&status=success" 0 "$(cat "$TMP/call")"
out="$(run 0)"; expect "a commit without one is refused" 1 "TESTS FAIL" $? "$out"
expect "and the refusal says what to do" 1 "Actions > Tests > Run workflow" 1 "$out"
out="$(run "")"; expect "no answer from GitHub is a refusal" 1 "TESTS FAIL" $? "$out"
out="$(run null)"; expect "an answer that is not a number is a refusal" 1 "TESTS FAIL" $? "$out"

[ "$FAILS" -eq 0 ] && echo "ALL PASSED" || { echo "$FAILS FAILED"; exit 1; }
