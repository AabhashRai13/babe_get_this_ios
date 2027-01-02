#!/usr/bin/env bash
# Fails unless the commit being released has a passing run of tests.yml.
# Reads: GITHUB_REPOSITORY, GITHUB_SHA and GH_TOKEN (with actions: read).
set -euo pipefail

passing_runs="$(gh api --jq .total_count \
  "repos/${GITHUB_REPOSITORY:?}/actions/workflows/tests.yml/runs?head_sha=${GITHUB_SHA:?}&status=success")" || passing_runs=""

if ! [[ "$passing_runs" =~ ^[1-9][0-9]*$ ]]; then
  echo "TESTS FAIL: commit $GITHUB_SHA has no passing test run, so it is not released." >&2
  echo "Start one with Actions > Tests > Run workflow on the same branch, and release once it is green." >&2
  exit 1
fi
echo "TESTS PASS: $passing_runs passing test run(s) for commit $GITHUB_SHA"
