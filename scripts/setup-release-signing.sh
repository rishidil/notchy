#!/bin/bash
# One-time setup so GitHub can sign releases with the same certificate as every earlier release (the in-app updater
# refuses updates signed any other way). After this, merging a PR that bumps the version publishes it.
#
# 1. Open Keychain Access → login → My Certificates, right-click "Notch Island Dev" → Export "Notch Island Dev"…
#    Save it as a .p12 file and choose a password.
# 2. Run: ./scripts/setup-release-signing.sh ~/Desktop/Notch\ Island\ Dev.p12
# 3. Delete the .p12 file.
#
# The certificate and password are stored as encrypted GitHub Actions secrets (NOTCHY_SIGNING_P12 and
# NOTCHY_SIGNING_PASSWORD). They're only available to the release job on main, never to pull requests from forks.
set -euo pipefail

P12="${1:?Usage: $0 path/to/certificate.p12}"
[ -f "$P12" ] || { echo "Can't find $P12" >&2; exit 1; }

read -rsp "Password you chose when exporting: " PASS
echo

# Check the file and password before uploading anything.
CHECK="$(mktemp -d)/check.keychain-db"
security create-keychain -p check "$CHECK" >/dev/null
trap 'security delete-keychain "$CHECK" 2>/dev/null || true' EXIT
if ! security import "$P12" -k "$CHECK" -P "$PASS" >/dev/null 2>&1; then
  echo "That password doesn't open $P12. Try again." >&2
  exit 1
fi
if ! security find-identity -p codesigning "$CHECK" | grep -q '"Notch Island Dev"'; then
  echo "$P12 doesn't contain the Notch Island Dev certificate. Export that one from Keychain Access." >&2
  exit 1
fi

base64 -i "$P12" | gh secret set NOTCHY_SIGNING_P12
printf %s "$PASS" | gh secret set NOTCHY_SIGNING_PASSWORD
echo "Done. GitHub can now sign releases. Delete $P12."
