#!/usr/bin/env bash
# Fails when a pull request build was given production settings: a pull request can change the scripts
# and tests that run here, so it could read them. Prints names, never values.
set -euo pipefail

names="$(compgen -v PROD_ | tr '\n' ' ')" || true
if [ -n "$names" ]; then
  echo "SETTINGS FAIL: remove these from the pull request workflow in App Store Connect: $names" >&2
  exit 1
fi
