#!/usr/bin/env bash
# Prepare the opt-in Flutter workspace beside the regular TipStroke Xcode project.
set -euo pipefail
cd "$(dirname "$0")/.."
(cd flutter_lab && flutter pub get && flutter precache --ios)
source_project=ios/TipStroke.xcodeproj
host_project=ios/TipStrokeFlutter.xcodeproj
mkdir -p "$host_project/xcshareddata/xcschemes"
cp "$source_project/project.pbxproj" "$host_project/project.pbxproj"
sed 's/container:TipStroke.xcodeproj/container:TipStrokeFlutter.xcodeproj/g' \
  "$source_project/xcshareddata/xcschemes/TipStroke.xcscheme" > "$host_project/xcshareddata/xcschemes/TipStroke.xcscheme"
# The module's podhelper generates build phases relative to the app SRCROOT.
cp ios/Podfile.flutter ios/Podfile
(cd ios && pod install)
