#!/usr/bin/env bash
# Run the shared Dart codec entry point in a real app process on the CI simulator.
set -euo pipefail
out=build/codec-check
mkdir -p "$out"
case "$1" in
    android)
        apk=build/app/outputs/flutter-apk/app-debug.apk
        [ -f "$apk" ]
        adb install -r "$apk"
        aapt=$(find "$ANDROID_HOME/build-tools" -name aapt | sort -V | tail -1)
        "$aapt" dump badging "$apk" > "$out/android-package.txt"
        pkg=$(sed -n "s/^package: name='\([^']*\)'.*/\1/p" "$out/android-package.txt")
        activity=$(sed -n "s/^launchable-activity: name='\([^']*\)'.*/\1/p" "$out/android-package.txt")
        adb shell run-as "$pkg" rm -f files/codec-smoke.txt files/texture-preview-ready files/texture-preview.png
        adb shell run-as "$pkg" mkdir -p files
        adb shell -T "run-as '$pkg' sh -c 'cat >files/video-with-longer-audio.mp4'" < tools/fixtures/video-with-longer-audio.mp4
        adb shell -T "run-as '$pkg' sh -c 'cat >files/three-colors-20min.mp4'" < tools/fixtures/three-colors-20min.mp4
        if [[ "${TIPSTROKE_EPISODE_EXPORT:-false}" == true ]]; then
            adb shell -T "run-as '$pkg' sh -c 'cat >files/motion-episode.mp4'" < build/motion-fixture/motion-episode.mp4
        fi
        adb shell am start -W -n "$pkg/$activity"
        texture_ready() { adb shell run-as "$pkg" test -f files/texture-preview-ready; }
        capture_texture() {
            # Consume exactly one request before delivering its atomic PNG.
            adb shell run-as "$pkg" rm files/texture-preview-ready
            if [[ -f "$out/texture-preview.png" ]]; then
                cp "$out/texture-preview.png" "$out/texture-before-$i.png"
            fi
            # A stalled Pixel Launcher can cover the running editor on cold API 35
            # emulators. Dismiss only its system Wait dialog, never an app ANR.
            if adb shell dumpsys window windows | grep -E 'mCurrentFocus=.*(nexuslauncher|Pixel Launcher)' >/dev/null; then
                adb shell uiautomator dump /data/local/tmp/codec-window.xml >/dev/null
                adb exec-out cat /data/local/tmp/codec-window.xml > "$out/launcher-window.xml"
                python3 - "$out/launcher-window.xml" <<'PYTHON'
import re, subprocess, sys
import xml.etree.ElementTree as ET
nodes = [node.attrib for node in ET.parse(sys.argv[1]).iter("node")]
if any(n.get("package") == "android" and "Pixel Launcher isn't responding" in n.get("text", "").replace("’", "'") for n in nodes):
    wait = next(n for n in nodes if n.get("resource-id") == "android:id/aerr_wait")
    left, top, right, bottom = map(int, re.findall(r"\d+", wait["bounds"]))
    subprocess.run(["adb", "shell", "input", "tap", str((left + right) // 2), str((top + bottom) // 2)], check=True)
PYTHON
                sleep 1
            fi
            adb exec-out screencap -p > "$out/texture-preview.png"
            adb shell -T "run-as '$pkg' sh -c 'cat >files/texture-preview.tmp && mv files/texture-preview.tmp files/texture-preview.png'" < "$out/texture-preview.png"
        }
        read_report() { adb exec-out run-as "$pkg" cat files/codec-smoke.txt 2>/dev/null; }
        read_scene() {
            # A transient adb error here must not lose a completed codec run.
            # Verify the exact scene size before passing it on to comparison.
            local remote=/data/local/tmp/tipstroke-brush-scene.argb
            local partial="$out/brush-scene.argb.partial"
            local attempt
            rm -f "$out/brush-scene.argb" "$partial"
            for attempt in 1 2 3; do
                rm -f "$partial"
                if adb shell -T "run-as '$pkg' cat files/brush-scene.argb > '$remote'" &&
                    adb pull "$remote" "$partial" &&
                    [[ $(wc -c < "$partial") -eq $((256 * 416 * 4)) ]]; then
                    mv "$partial" "$out/brush-scene.argb" || return 1
                    return 0
                fi
                echo "Android brush scene transfer failed (attempt $attempt/3)." >&2
                if [[ "$attempt" != 3 ]]; then sleep 1; fi
            done
            rm -f "$partial"
            return 1
        }
        diagnostics() { adb logcat -d -s AndroidRuntime:E flutter:I MediaCodec:E > "$out/runtime.log"; }
        ;;
    ios)
        app=$(find build/ios/iphonesimulator -maxdepth 1 -name '*.app' -print -quit)
        [ -d "$app" ]
        pkg=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
        device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys; print(next(d["udid"] for group in json.load(sys.stdin)["devices"].values() for d in group if d["name"].startswith("iPhone") and d["isAvailable"]))')
        xcrun simctl boot "$device"
        xcrun simctl bootstatus "$device" -b
        xcrun simctl install "$device" "$app"
        sandbox=$(xcrun simctl get_app_container "$device" "$pkg" data)
        support="$sandbox/Library/Application Support"
        mkdir -p "$support"
        cp tools/fixtures/three-colors-20min.mp4 "$support/"
        if [[ "${TIPSTROKE_EPISODE_EXPORT:-false}" == true ]]; then
            cp build/motion-fixture/motion-episode.mp4 "$support/"
        fi
        rm -f "$support/codec-smoke.txt" "$support/texture-preview-ready" "$support/texture-preview.png"
        texture_ready() { test -f "$support/texture-preview-ready"; }
        capture_texture() {
            xcrun simctl io "$device" screenshot "$out/texture-preview.png"
            cp "$out/texture-preview.png" "$support/texture-preview.tmp"
            mv "$support/texture-preview.tmp" "$support/texture-preview.png"
        }
        # simctl launch can return long after Dart starts. Observe the sandbox
        # before launching so screenshot delivery does not wait on that command.
        (
            until texture_ready; do sleep .25; done
            echo "Texture capture requested at $(date -u)"
            capture_texture
            echo "Texture delivered at $(date -u)"
        ) &
        screenshot_pid=$!
        trap 'kill "$screenshot_pid" 2>/dev/null || true' EXIT
        xcrun simctl launch "$device" "$pkg"
        read_report() { cat "$sandbox/Library/Application Support/codec-smoke.txt" 2>/dev/null; }
        read_scene() { cp "$support/brush-scene.argb" "$out/brush-scene.argb"; }
        diagnostics() { xcrun simctl spawn "$device" log show --last 3m --predicate 'process == "Runner"' > "$out/runtime.log"; }
        ;;
    *) exit 2 ;;
esac
captured=
saved_movie=
report_polls=90
# Allow the iOS app to finish its screenshot wait and write the pixel report.
if [[ "$1" == ios ]]; then report_polls=900; fi
if [[ "${TIPSTROKE_EPISODE_EXPORT:-false}" == true ]]; then report_polls=6000; fi
for ((i=0; i<report_polls; i++)); do
    if [[ "$1" == android ]] && texture_ready; then
        capture_texture
        captured=yes
    fi
    if [[ "$1" == android && -n "$captured" && -z "$saved_movie" ]] &&
        adb shell dumpsys window | grep -Ei 'mCurrentFocus.*documentsui' > /dev/null; then
        adb shell uiautomator dump /sdcard/codec-files.xml > /dev/null
        button=$(adb exec-out cat /sdcard/codec-files.xml | python3 -c '
import re, sys, xml.etree.ElementTree as ET
for node in ET.parse(sys.stdin).iter("node"):
    if node.get("text", "").lower() == "save" and node.get("enabled") == "true":
        x, y, right, bottom = map(int, re.findall(r"-?\d+", node.get("bounds")))
        print((x + right) // 2, (y + bottom) // 2)
        break')
        if [[ -n "$button" ]]; then
            read -r x y <<< "$button"
            adb shell input tap "$x" "$y"
            saved_movie=yes
        fi
    fi
    read_report > "$out/report.txt" || true
    if grep -q '^passed ' "$out/report.txt"; then
        if [[ "$1" == android ]]; then
            adb exec-out run-as "$pkg" cat files/codec-smoke.mp4 > "$out/source.mp4"
            # DocumentsUI chooses the initial directory for the emulator image.
            # Locate the actual public document independently of the app.
            movie_path=$(adb shell "find /storage/emulated/0 -name tipstroke-codec-export.mp4 2>/dev/null || true" | tr -d '\r' | head -n 1)
            if [[ -z "$movie_path" ]]; then
                echo "Files reported success, but its public movie was not found."
                cat "$out/report.txt"
                exit 1
            fi
            adb exec-out cat "$movie_path" > "$out/exported.mp4"
            cmp "$out/source.mp4" "$out/exported.mp4"
        fi
        if ! read_scene || [[ $(wc -c < "$out/brush-scene.argb") -ne $((256 * 416 * 4)) ]]; then
            echo "Unable to retrieve a complete $1 brush scene." >&2
            diagnostics || true
            exit 1
        fi
        cat "$out/report.txt"
        exit 0
    fi
    if grep -qi '^failed' "$out/report.txt"; then break; fi
    sleep 1
done
cat "$out/report.txt"
diagnostics
exit 1
