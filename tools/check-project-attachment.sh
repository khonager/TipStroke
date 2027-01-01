#!/usr/bin/env bash
# Exercise the real Android VIEW receiver, including its display-name handling.
set -euo pipefail
app=dev.tipstroke.app.debug
apk=build/app/outputs/flutter-apk/app-debug.apk
if [[ ${CI:-} == true ]]; then
  # Package both sides under the same runner's current debug certificate.
  # A cached APK signed by another runner cannot host instrumentation.
  android/gradlew -p android :app:packageDebug --rerun :app:packageDebugAndroidTest --rerun
  apk=build/app/outputs/apk/debug/app-debug.apk
fi
adb install -r "$apk"
adb shell run-as "$app" mkdir -p cache/share_plus
adb shell -T "run-as $app sh -c 'cat > cache/share_plus/document.bin'" < attachment.tipstroke
# sys.boot_completed can precede the launcher and pending boot broadcasts.
# Let the emulator settle before delivering the one-shot cold-start intent.
adb shell wm dismiss-keyguard
timeout 90s adb shell am wait-for-broadcast-idle
adb shell am start -W -a android.intent.action.VIEW -t application/octet-stream \
  -d "content://$app.flutter.share_provider/cache/document.bin" -p "$app"
for attempt in {1..120}; do
  path=$(adb shell run-as "$app" find files/flutter-ink-lab/projects -name sketch.bin 2>/dev/null || true)
  if [[ "$path" == files/flutter-ink-lab/projects/*/sketch.bin && "$path" != *"/."* && "$path" != *$'\n'* ]]; then
    adb exec-out run-as "$app" cat "$path" > received-sketch.bin
    test -s received-sketch.bin
    adb shell run-as "$app" cat "${path%/*}/name.txt" | grep -F 'Café'
    echo 'Renamed project opened in the Android gallery.'
    if [[ ${CI:-} == true ]]; then
      adb install -r -t build/app/outputs/apk/androidTest/debug/app-debug-androidTest.apk
      # am instrument can exit zero even on test failure or a missing selector.
      report=$(timeout 120s adb shell am instrument -w \
        -e class 'dev.tipstroke.media.AndroidDocumentTest#sameNameDownloadsStayPublished' \
        "$app.test/androidx.test.runner.AndroidJUnitRunner" | tr -d '\r')
      echo "$report"
      grep -Fx 'OK (1 test)' <<< "$report"
      # Run only on the disposable GitHub Actions emulator or explicit opt-in.
      # This creates one drawing and temporarily seeds the emulator's brush settings.
      if [[ ${TIPSTROKE_INPUT_WATCHDOG:-} == 1 || ${GITHUB_ACTIONS:-} == true ]]; then
        [[ $(adb shell getprop ro.boot.qemu | tr -d '\r') == 1 || $(adb shell getprop ro.kernel.qemu | tr -d '\r') == 1 ]]
        before=$(adb shell date +%s | tr -d '\r')
        status=0
        report=$(timeout 120s adb shell am instrument -w -e disposable true \
          -e class 'dev.tipstroke.app.StrokeWatchdogTest#viewportBurst' \
          "$app.test/androidx.test.runner.AndroidJUnitRunner" | tr -d '\r') || status=$?
        echo "$report"
        timeout 10s adb logcat -d -s StrokeWatchdog:I AndroidRuntime:E | tail -40 || true
        # Aggregate debug costs only. Do not dump unrelated Flutter output.
        timeout 10s adb logcat -d -s flutter:I | grep -E 'InkWatch (zoom|commit) ' | tail -20 || true
        anr=$(timeout 10s adb logcat -d -b events -v epoch -s am_anr:I | \
          awk -v start="$before" -v app="$app" '$1 >= start && index($0, app)')
        if [[ $status != 0 || -n "$anr" ]] || ! grep -Fxq 'OK (1 test)' <<< "$report"; then
          echo "$anr"
          timeout 10s adb shell dumpsys input | grep -E 'WaitQueue|PendingEvent|tipstroke|responsive=' | tail -30 || true
          exit 1
        fi
        # A new instrumentation process starts cold, then receives SEND and VIEW warm.
        adb shell run-as "$app" mkdir -p cache/share_plus
        adb shell -T "run-as $app sh -c 'cat > cache/share_plus/synthetic.bin'" < test/fixtures/flutter_custom.tipbrushpack
        adb shell -T "run-as $app sh -c 'cat > cache/share_plus/second.bin'" < attachment.tipstroke
        report=$(timeout 150s adb shell am instrument -w -e disposable true \
          -e class 'dev.tipstroke.app.AttachmentTest#tips' \
          "$app.test/androidx.test.runner.AndroidJUnitRunner" | tr -d '\r')
        echo "$report"
        grep -Fxq 'OK (1 test)' <<< "$report"
      fi
    fi
    exit 0
  fi
  sleep 1
done
adb shell run-as "$app" ls -la files/flutter-ink-lab/projects || true
adb logcat -d -s flutter AndroidRuntime ActivityTaskManager ActivityManager | tail -120
exit 1
