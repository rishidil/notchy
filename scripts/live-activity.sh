#!/bin/bash
# Sourced by build.sh and scripts/test.sh. ActivityKit existed in earlier SDKs but was unavailable on Mac.
supports_live_activities() {
  local version
  version=$(xcrun --sdk macosx --show-sdk-version) || return 1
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
    -module-name NotchyLiveActivity -sdk "$(xcrun --sdk macosx --show-sdk-path)" -O -DNOTCHY_ACTIVITYKIT \
    Sources/NotchIsland/IslandStatus.swift Sources/NotchyLiveActivity/NotchyLiveActivity.swift \
    -o "$extension/Contents/MacOS/NotchyLiveActivity"
  plutil -insert NSSupportsLiveActivities -bool YES "$app/Contents/Info.plist"
}
