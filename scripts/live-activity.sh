#!/bin/bash
# Sourced by build.sh and scripts/test.sh. ActivityKit existed in earlier SDKs but was unavailable on Mac.
supports_live_activities() {
  local version
  if [ -n "${SDKROOT:-}" ]; then
    version=$(xcrun --sdk "$SDKROOT" --show-sdk-version) || return 1
  else
    version=$(xcrun --sdk macosx --show-sdk-version) || return 1
  fi
  awk -F. '{exit !($1 > 27 || ($1 == 27 && $2 >= 3))}' <<< "$version"
}

build_live_activity() {
  local app="$1" extension="$2" key path
  # Swift Build adds the build Mac's Xcode directory to the runtime search path. Ship system Swift only.
  xcrun otool -l "$app/Contents/MacOS/Notchy" |
    sed -nE 's|^ *path (/.+\.xctoolchain/usr/lib/swift[^/]*/macosx) \(offset [0-9]+\)$|\1|p' |
    while IFS= read -r path; do
      xcrun install_name_tool -delete_rpath "$path" "$app/Contents/MacOS/Notchy"
    done
  mkdir -p "$extension/Contents/MacOS"
  cp Resources/NotchyLiveActivity.plist "$extension/Contents/Info.plist"
  for key in CFBundleShortVersionString CFBundleVersion; do
    plutil -insert "$key" -string "$(plutil -extract "$key" raw "$app/Contents/Info.plist")" "$extension/Contents/Info.plist"
  done
  xcrun swiftc -application-extension -parse-as-library -target arm64-apple-macosx27.3 \
    -module-name NotchyLiveActivity -sdk "$(xcrun --sdk "${SDKROOT:-macosx}" --show-sdk-path)" -O -DNOTCHY_ACTIVITYKIT \
    Sources/NotchIsland/IslandStatus.swift Sources/NotchyLiveActivity/NotchyLiveActivity.swift \
    -o "$extension/Contents/MacOS/NotchyLiveActivity"
  plutil -insert NSSupportsLiveActivities -bool YES "$app/Contents/Info.plist"
}

# The macOS 27.3 SDK declares SwiftUI's @State as a macro whose plugin ships only with Xcode, so with just the
# Command Line Tools nothing that uses @State compiles. If the default SDK can't build a tiny @State view, use the
# newest installed SDK that can (exported as SDKROOT for swift build/test). Full Xcode and CI keep the default SDK.
use_buildable_sdk() {
  [ -n "${SDKROOT:-}" ] && return 0
  local probe dir sdk
  probe=$(mktemp -d)
  printf 'import SwiftUI\nstruct ProbeView: View { @State var n = 0; var body: some View { Text("\\(n)") } }\n' > "$probe/probe.swift"
  if xcrun swiftc -typecheck "$probe/probe.swift" >/dev/null 2>&1; then rm -rf "$probe"; return 0; fi
  dir="$(xcode-select -p)/SDKs"
  for sdk in $(ls -d "$dir"/MacOSX[0-9]*.sdk 2>/dev/null | sort -rV); do
    if xcrun swiftc -sdk "$sdk" -typecheck "$probe/probe.swift" >/dev/null 2>&1; then
      export SDKROOT="$sdk"
      echo "Using $(basename "$sdk"): the default SDK's SwiftUI needs macros that only Xcode includes."
      break
    fi
  done
  rm -rf "$probe"
}
