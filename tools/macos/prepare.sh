#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
flutter pub get --enforce-lockfile
icons=macos/Runner/Assets.xcassets/AppIcon.appiconset
source_icon=android/app/src/main/res/drawable-nodpi/tipstroke_launcher.png
for side in 16 32 64 128 256 512 1024; do
  sips -z "$side" "$side" "$source_icon" --out "$icons/app_icon_$side.png" >/dev/null
done
