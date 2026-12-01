#!/usr/bin/env bash
# Build the embedded editor and plugins into the Maven repository consumed by the Android host.
set -euo pipefail
cd "$(dirname "$0")/../flutter_lab"
case "${1:-release}" in
  debug) variants=(--debug --no-release) ;;
  release) variants=(--no-debug --release) ;;
  both) variants=(--debug --release) ;;
  *) echo "Usage: $0 [debug|release|both]" >&2; exit 2 ;;
esac
flutter pub get
bash ../tools/configure-flutter-android.sh
flutter build aar "${variants[@]}" --no-profile --build-number=1.0
