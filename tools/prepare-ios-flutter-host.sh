#!/usr/bin/env bash
# Resolve Flutter plugins and CocoaPods for direct Xcode builds.
set -euo pipefail
cd "$(dirname "$0")/.."
# Provision the wrapper before Xcode starts compiling. A short disconnect
# while fetching Gradle should retry the download, not the whole simulator job.
if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
  for attempt in 1 2 3; do
    if legacy/gradlew --version; then break; fi
    if [[ $attempt == 3 ]]; then exit 1; fi
    sleep "$((attempt * 3))"
  done
fi
flutter pub get
flutter precache --ios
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
