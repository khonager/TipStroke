#!/usr/bin/env bash
# Run the shared Dart codec entry point in a real app process on the CI simulator.
set -euo pipefail
out=build/codec-check
mkdir -p "$out"
case "$1" in
    android)
        apk=$(find flutter_lab/build -name 'app-debug.apk' -print -quit)
        [ -f "$apk" ]
        adb install -r "$apk"
        aapt=$(find "$ANDROID_HOME/build-tools" -name aapt | sort -V | tail -1)
        "$aapt" dump badging "$apk" > "$out/android-package.txt"
        pkg=$(sed -n "s/^package: name='\([^']*\)'.*/\1/p" "$out/android-package.txt")
        activity=$(sed -n "s/^launchable-activity: name='\([^']*\)'.*/\1/p" "$out/android-package.txt")
        adb shell am start -W -n "$pkg/$activity"
        read_report() { adb exec-out run-as "$pkg" cat files/codec-smoke.txt 2>/dev/null; }
        read_scene() { adb exec-out run-as "$pkg" cat files/brush-scene.argb; }
        diagnostics() { adb logcat -d -s AndroidRuntime:E flutter:I MediaCodec:E > "$out/runtime.log"; }
        ;;
    ios)
        app=$(find flutter_lab/build/ios/iphonesimulator -maxdepth 1 -name '*.app' -print -quit)
        [ -d "$app" ]
        pkg=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
        device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for group in json.load(sys.stdin)["devices"].values() for d in group if d["name"].startswith("iPhone") and d["isAvailable"]))')
        xcrun simctl boot "$device"
        xcrun simctl bootstatus "$device" -b
        xcrun simctl install "$device" "$app"
        xcrun simctl launch "$device" "$pkg"
        sandbox=$(xcrun simctl get_app_container "$device" "$pkg" data)
        read_report() { cat "$sandbox/Library/Application Support/codec-smoke.txt" 2>/dev/null; }
        read_scene() { cat "$sandbox/Library/Application Support/brush-scene.argb"; }
        diagnostics() { xcrun simctl spawn "$device" log show --last 3m --predicate 'process == "Runner"' > "$out/runtime.log"; }
        ;;
    *) exit 2 ;;
esac
for ((i=0; i<90; i++)); do
    read_report > "$out/report.txt" || true
    if grep -q '^passed ' "$out/report.txt"; then
        read_scene > "$out/brush-scene.argb"
        test "$(wc -c < "$out/brush-scene.argb")" -eq 262144
        cat "$out/report.txt"
        exit 0
    fi
    if grep -qi '^failed' "$out/report.txt"; then break; fi
    sleep 1
done
cat "$out/report.txt"
diagnostics
exit 1
