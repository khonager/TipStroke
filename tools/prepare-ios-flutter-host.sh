#!/usr/bin/env bash
# Prepare the shared editor workspace from the native TipStroke host project.
set -euo pipefail
cd "$(dirname "$0")/.."
# Provision the wrapper before Xcode starts compiling. A short disconnect
# while fetching Gradle should retry the download, not the whole simulator job.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  for attempt in 1 2 3; do
    if ./gradlew --version; then break; fi
    if [[ $attempt == 3 ]]; then exit 1; fi
    sleep "$((attempt * 3))"
  done
fi
(cd flutter_lab && flutter pub get && flutter precache --ios)
source_project=ios/TipStroke.xcodeproj
host_project=ios/TipStrokeFlutter.xcodeproj
mkdir -p "$host_project/xcshareddata/xcschemes"
cp "$source_project/project.pbxproj" "$host_project/project.pbxproj"
sed 's/container:TipStroke.xcodeproj/container:TipStrokeFlutter.xcodeproj/g' \
  "$source_project/xcshareddata/xcschemes/TipStroke.xcscheme" > "$host_project/xcshareddata/xcschemes/TipStroke.xcscheme"
# The module's podhelper generates build phases relative to the app SRCROOT.
cp ios/Podfile.flutter ios/Podfile
cd ios
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  # The CocoaPods spec CDN can fail to initialize on a fresh runner.
  for attempt in 1 2 3 4; do
    # Explicitly register the CDN if automatic detection tried a Git clone.
    if [[ $attempt -gt 1 && ! -d "$HOME/.cocoapods/repos/trunk" ]]; then
      pod repo add-cdn trunk https://cdn.cocoapods.org/ || true
    fi
    if pod install; then exit 0; fi
    if [[ $attempt == 4 ]]; then exit 1; fi
    sleep "$((attempt * 15))"
  done
else
  pod install
fi
