#!/bin/bash
# Checks that an app is signed with the Notchy release certificate, the one every earlier release used. The in-app
# updater refuses updates signed any other way, so never publish a build that fails this check.
#
# Usage: ./scripts/verify-release-signature.sh [path/to/Notchy.app]   (default: build/Notchy.app)
#
# The pin is the SHA-1 of the "Notch Island Dev" leaf certificate (public, not a secret). It matches
# `security find-certificate -c "Notch Island Dev" -Z` and the designated requirement of every published release.
# A different certificate with the same name fails this check.
set -euo pipefail

RELEASE_CERT_SHA1="a9f53dec8a7845c643d484596e3aa8feafbffef7"
APP="${1:-build/Notchy.app}"

[ -d "$APP" ] || { echo "Can't find $APP. Build it first with ./build.sh dmg." >&2; exit 1; }

# Nested code (the Live Activity extension) must carry the same certificate as the app around it.
EXTENSION="$APP/Contents/PlugIns/NotchyLiveActivity.appex"
if [ -d "$EXTENSION" ] && ! codesign --verify --strict \
    -R="certificate leaf = H\"$RELEASE_CERT_SHA1\"" "$EXTENSION"; then
  echo "$EXTENSION isn't signed with the Notchy release certificate (SHA-1 $RELEASE_CERT_SHA1). Don't publish it." >&2
  exit 1
fi

if codesign --verify --deep --strict \
    -R="identifier \"dev.notchisland.app\" and certificate leaf = H\"$RELEASE_CERT_SHA1\"" "$APP"; then
  echo "$APP is signed with the Notchy release certificate."
else
  echo "$APP isn't signed with the Notchy release certificate (SHA-1 $RELEASE_CERT_SHA1)." >&2
  echo "Don't publish it: existing installs would refuse the update. Sign with the original certificate." >&2
  exit 1
fi
