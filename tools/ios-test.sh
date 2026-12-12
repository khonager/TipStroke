#!/bin/bash
# Runs the real app-hosted raster/persistence tests and UI flow on both device families.
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v xcodebuild >/dev/null 2>&1; then
    echo 'iOS tests require macOS with Xcode. Run the ios-simulator workflow in Codemagic.' >&2
    exit 1
fi
if [[ "${1:-}" == '--flutter' ]]; then shift; fi
bash tools/prepare-ios-flutter-host.sh
mkdir -p build/ios
# Resolve available devices dynamically instead of pinning a simulator model/runtime that may not be installed.
xcrun simctl list devices available --json > build/ios/simulators.json
python3 - "${1:-both}" <<'PY' > build/ios/test-devices.tsv
import json
import sys
with open('build/ios/simulators.json') as stream:
    runtimes = json.load(stream)['devices']
family_arg = sys.argv[1]
if family_arg not in ('both', 'iPhone', 'iPad'):
    raise SystemExit('Expected iPhone, iPad or both')
for family in (('iPhone', 'iPad') if family_arg == 'both' else (family_arg,)):
    candidates = [(runtime, device) for runtime, devices in runtimes.items() if '.iOS-' in runtime
                  for device in devices if device.get('isAvailable') and device['name'].startswith(family)]
    if not candidates:
        raise SystemExit(f'No available {family} simulator. Install an iOS Simulator runtime in Xcode.')
    runtime, device = candidates[0]
    print(f"{family}\t{device['deviceTypeIdentifier']}\t{runtime}")
PY
result=0
summary=()
while IFS=$'\t' read -r family model runtime; do
    result_bundle="build/ios/${family}-$(date +%s).xcresult"
    printf '\nRunning %s simulator tests (%s)\n' "$family" "$result_bundle"
    if (
        device=$(xcrun simctl create "TipStroke test $family" "$model" "$runtime") || exit 1
        trap 'xcrun simctl delete "$device"' EXIT
        bash tools/test-ios-simulator.sh "$device" build/ios/DerivedData "$result_bundle" </dev/null
    ); then
        summary+=("$family passed ($result_bundle)")
    else
        summary+=("$family failed (xcodebuild exit $?, $result_bundle)")
        result=1
    fi
done < build/ios/test-devices.tsv
printf '\nSimulator test summary\n'
printf '  %s\n' "${summary[@]}"
exit "$result"
