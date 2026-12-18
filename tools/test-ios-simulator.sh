#!/usr/bin/env bash
# Run the app and UI tests on a fresh, disposable simulator.
set -euo pipefail
device=$1
derived=$2
result=$3
shift 3
build_args=(-workspace ios/Runner.xcworkspace -scheme Runner -configuration Debug
  -destination "platform=iOS Simulator,id=$device" -parallel-testing-enabled NO
  -derivedDataPath "$derived"
  'OTHER_SWIFT_FLAGS=$(inherited) -D TIPSTROKE_FLUTTER_HOST' CODE_SIGNING_ALLOWED=NO)
# Keep the cold simulator and its background services out of the compiler's
# memory budget. Building for a destination only needs its device ID.
xcodebuild build-for-testing -quiet "${build_args[@]}"
echo "Booting the simulator for installation"
xcrun simctl bootstatus "$device" -b
app_id=de.khonager.tipstroke
xcrun simctl install "$device" "$derived/Build/Products/Debug-iphonesimulator/TipStroke.app"
container=$(xcrun simctl get_app_container "$device" "$app_id" data)
domain="$container/Library/Preferences/$app_id"
mkdir -p "$container/Library/Preferences"
saved='[{"id":"migration-paper","name":"Studio postcard","width":1280,"height":960}]'
xcrun simctl spawn "$device" defaults write "$domain" canvas.saved -string "$saved"
xcrun simctl spawn "$device" defaults write "$domain" canvas.favorites -string migration-paper
[[ "$(xcrun simctl spawn "$device" defaults read "$domain" canvas.saved)" == "$saved" ]]
[[ "$(xcrun simctl spawn "$device" defaults read "$domain" canvas.favorites)" == migration-paper ]]
# Seed an original UIKit revision in the existing application sandbox.
doc=817E2620-A68E-41C9-8151-A2E87CD84F50
rev=61A96C31-62D1-45B7-AE1E-76BDA195CB27
layer=34724320-5447-45A8-A158-330B91EFB44F
original="$container/Library/Application Support/TipStroke/$doc"
mkdir -p "$original/$rev"
printf '%s' "$rev" > "$original/current"
cat > "$original/$rev/manifest.json" <<JSON
{"format":"dev.tipstroke.ios.raster","schemaVersion":4,"id":"$doc","name":"Upgrade fixture","width":512,"height":512,"modified":0,"selectedLayer":"$layer","layers":[{"id":"$layer","name":"Ink","visible":true,"opacity":1,"tiles":[]}]}
JSON
# Drive the sensor from outside the sandboxed UI test process.
# Enroll after installation, immediately before running the tests.
sensor=com.apple.BiometricKit.enrollmentChanged
xcrun simctl spawn "$device" notifyutil -s "$sensor" 1
xcrun simctl spawn "$device" notifyutil -p "$sensor"
xcrun simctl spawn "$device" notifyutil -g "$sensor" | grep -Eq '(^|[^0-9])1$'
testlog=$(mktemp -t tipstroke-xctest.XXXXXX)
(
  until grep -Fq "testVaultRequiresAuthenticationAgainAfterReturningFromHome]' started" "$testlog"; do sleep 2; done
  while true; do
    xcrun simctl spawn "$device" notifyutil -p com.apple.BiometricKit_Sim.pearl.match
    xcrun simctl spawn "$device" notifyutil -p com.apple.BiometricKit_Sim.fingerTouch.match
    sleep 1
  done
) &
sensor_driver=$!
trap 'kill "$sensor_driver" 2>/dev/null || true
rm -f "$testlog"' EXIT
export NSUnbufferedIO=YES
xcodebuild test-without-building "${build_args[@]}" \
  "$@" -resultBundlePath "$result" | tee "$testlog" || {
      xcrun simctl spawn "$device" log show --last 4m --style compact \
        --predicate 'process == "coreauthd" OR subsystem BEGINSWITH "com.apple.LocalAuthentication"' | tail -120
      exit 1
    }
