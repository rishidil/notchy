#!/bin/bash
# Usage: scripts/appintents-metadata.sh <App.app>
#
# Writes <App.app>/Contents/Resources/Metadata.appintents, the file macOS reads to find Notchy's Shortcuts actions and
# Focus filter (Sources/NotchIsland/HomeLayoutIntents.swift). Xcode makes it with a build step that Command Line Tools
# don't have, so this does the same in two steps:
#   1. the Swift compiler type-checks the app and writes out its App Intents types (names, titles, fields);
#   2. scripts/appintents_metadata.py checks them against what it expects and writes the metadata.
# Any mismatch (a renamed type, a changed title, a new action) stops the build with a message saying what to update.
set -euo pipefail
cd "$(dirname "$0")/.."
# Run on its own, it picks the same SDK as ./build.sh (a no-op when build.sh already exported SDKROOT).
source scripts/live-activity.sh
use_buildable_sdk

APP="${1:?usage: scripts/appintents-metadata.sh <App.app>}"
SOURCE="Sources/NotchIsland/HomeLayoutIntents.swift"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

printf '%s' '["AppIntent","SetFocusFilterIntent","AppEnum","AppEntity","EntityQuery","AppShortcutsProvider","AppIntentsPackage","DynamicOptionsProvider","TransientEntity"]' \
  > "$WORK/protocols.json"

SOURCES=()
while IFS= read -r file; do SOURCES+=("$file"); done < <(find Sources/NotchIsland -name '*.swift' | sort)
grep -q 'SetFocusFilterIntent' "$SOURCE" || { echo "error: $SOURCE has no Focus filter." >&2; exit 1; }

# Type-checks the module (nothing is compiled) with the same SDK as the app build (use_buildable_sdk above).
# The driver, not the bare frontend, so it finds the same compiler plugins as `swift build`.
SDK=$(xcrun --sdk "${SDKROOT:-macosx}" --show-sdk-path)
if ! xcrun swiftc -typecheck -wmo -parse-as-library -module-name NotchIsland \
     -target "$(uname -m)-apple-macosx14.0" -sdk "$SDK" "${SOURCES[@]}" \
     -emit-const-values-path "$WORK/intents.swiftconstvalues" \
     -Xfrontend -const-gather-protocols-file -Xfrontend "$WORK/protocols.json" 2> "$WORK/compile.log"; then
  cat "$WORK/compile.log" >&2
  echo "error: couldn't read the App Intents in $SOURCE (see above)." >&2
  exit 1
fi
[ -s "$WORK/intents.swiftconstvalues" ] || { echo "error: the compiler wrote no App Intents list." >&2; exit 1; }

# Xcode stamps its own build number here; the SDK's is the closest thing Command Line Tools have.
TOOLS_VERSION=$(xcrun --sdk "${SDKROOT:-macosx}" --show-sdk-build-version 2>/dev/null || true)
python3 -I scripts/appintents_metadata.py "$WORK/intents.swiftconstvalues" "$APP/Contents/Resources/Metadata.appintents" \
  "${TOOLS_VERSION:-unknown}"
