#!/usr/bin/env bash
# Checks the production settings of the workflow's environment and writes them to
# Config/Secrets.xcconfig, where Config/Prod.xcconfig reads them. An empty or malformed one would
# switch something off in production without any error. Prints names, never values.
#
# Reads: CI_PRIMARY_REPOSITORY_PATH and the variables checked below; APP_STORE_ID is optional.
set -euo pipefail
SETTINGS_FILE="${CI_PRIMARY_REPOSITORY_PATH:?}/Config/Secrets.xcconfig"
PROBLEMS=()
LINES=()

require() {
  local name="$1" pattern="$2" expected="$3" value="${!1:-}"
  if [ -z "$value" ]; then
    PROBLEMS+=("$name is missing")
  elif ! [[ "$value" =~ $pattern ]]; then
    PROBLEMS+=("$name is not $expected")
  fi
  LINES+=("$name = $value")
}

require_same_client() {
  local id="${PROD_GOOGLE_IOS_CLIENT_ID:-}"
  [ "${PROD_GOOGLE_REVERSED_CLIENT_ID:-}" = "com.googleusercontent.apps.${id%.apps.googleusercontent.com}" ] \
    || PROBLEMS+=("PROD_GOOGLE_REVERSED_CLIENT_ID is not PROD_GOOGLE_IOS_CLIENT_ID reversed")
}

require_same_firebase_project() {
  local app_id="${PROD_FIREBASE_GOOGLE_APP_ID:-}"
  [[ "$app_id" == "1:${PROD_FIREBASE_GCM_SENDER_ID:-}:"* ]] \
    || PROBLEMS+=("PROD_FIREBASE_GOOGLE_APP_ID and PROD_FIREBASE_GCM_SENDER_ID are from different Firebase projects")
}

# In an xcconfig file `//` starts a comment, so a URL is written https:/$()/host.
PROD_SUPABASE_URL="$(sed 's|://|:/$()/|' <<<"${PROD_SUPABASE_URL:-}")"

require PROD_SUPABASE_URL '^https:/\$\(\)/[A-Za-z0-9.-]+$' "an https address without a path"
require PROD_SUPABASE_ANON_KEY '^[A-Za-z0-9._-]+$' "a Supabase key"
require PROD_GOOGLE_IOS_CLIENT_ID '^[A-Za-z0-9-]+\.apps\.googleusercontent\.com$' "a Google client id"
require PROD_GOOGLE_REVERSED_CLIENT_ID '^com\.googleusercontent\.apps\.[A-Za-z0-9-]+$' "a reversed Google client id"
require PROD_FIREBASE_GOOGLE_APP_ID '^1:[0-9]+:ios:[0-9a-fA-F]+$' "the id of an iOS Firebase app"
require PROD_FIREBASE_GCM_SENDER_ID '^[0-9]+$' "a number"
require PROD_FIREBASE_API_KEY '^[A-Za-z0-9_-]+$' "a Firebase API key"
require PROD_FIREBASE_PROJECT_ID '^[a-z0-9-]+$' "a Firebase project id"
[ -z "${APP_STORE_ID:-}" ] || require APP_STORE_ID '^[0-9]+$' "a number"
if [ "${#PROBLEMS[@]}" -eq 0 ]; then
  require_same_client
  require_same_firebase_project
fi

if [ "${#PROBLEMS[@]}" -gt 0 ]; then
  echo "SETTINGS FAIL: fix these in the environment of the TestFlight workflow in App Store Connect:" >&2
  printf '  %s\n' "${PROBLEMS[@]}" >&2
  exit 1
fi
(umask 077 && printf '%s\n' "${LINES[@]}" > "$SETTINGS_FILE")
echo "SETTINGS PASS: ${#LINES[@]} production settings are in place"
