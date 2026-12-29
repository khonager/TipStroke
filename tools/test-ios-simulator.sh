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
xcrun simctl install "$device" "$derived/Build/Products/Debug-iphonesimulator/TipStroke.app"
# Drive the sensor from outside the sandboxed UI test process.
# Enroll after installation, immediately before running the tests.
sensor=com.apple.BiometricKit.enrollmentChanged
xcrun simctl spawn "$device" notifyutil -s "$sensor" 1
xcrun simctl spawn "$device" notifyutil -p "$sensor"
xcrun simctl spawn "$device" notifyutil -g "$sensor" | grep -Eq '(^|[^0-9])1$'
testlog=$(mktemp -t tipstroke-xctest.XXXXXX)
(
  until grep -Fq "testVaultRequiresAuthenticationAgainAfterReturningFromHome]' started" "$testlog"; do sleep 2; done
  while ! grep -Eq "testVaultRequiresAuthenticationAgainAfterReturningFromHome]' (passed|failed|skipped)" "$testlog"; do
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
      # An unresponsive simulator can hang log show long after XCTest exits.
      # Keep the original test failure and let CI upload the result bundle.
      python3 - "$device" <<'PY' | tail -120
import subprocess, sys
try:
    subprocess.run([
        "xcrun", "simctl", "spawn", sys.argv[1], "log", "show", "--last", "4m",
        "--style", "compact", "--predicate",
        'process == "coreauthd" OR subsystem BEGINSWITH "com.apple.LocalAuthentication"',
    ], timeout=45)
except subprocess.TimeoutExpired:
    print("Simulator log collection timed out after 45 seconds.", file=sys.stderr)
PY
      exit 1
    }
