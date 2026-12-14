#!/usr/bin/env bash
# Exercise the real Android VIEW receiver, including its display-name handling.
set -euo pipefail
app=dev.tipstroke.app.debug
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb shell run-as "$app" mkdir -p cache/share_plus
adb shell -T "run-as $app sh -c 'cat > cache/share_plus/document.bin'" < attachment.tipstroke
adb shell am start -W -a android.intent.action.VIEW -t application/octet-stream \
  -d "content://$app.flutter.share_provider/cache/document.bin" -p "$app"
for attempt in {1..60}; do
  path=$(adb shell run-as "$app" find files/flutter-ink-lab/projects -name sketch.bin 2>/dev/null || true)
  if [[ -n "$path" && "$path" != *"/."* && "$path" != *$'\n'* ]]; then
    adb exec-out run-as "$app" cat "$path" > received-sketch.bin
    test -s received-sketch.bin
    adb shell run-as "$app" cat "${path%/*}/name.txt" | grep -F 'Café'
    echo 'Renamed project opened in the Android gallery.'
    exit 0
  fi
  sleep 1
done
adb logcat -d -s flutter AndroidRuntime | tail -80
exit 1
