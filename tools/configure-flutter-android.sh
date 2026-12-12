#!/usr/bin/env bash
# Apply TipStroke's Android SDK settings to the ephemeral Flutter module build
# after flutter pub get. Leaves the pub cache and other Gradle projects alone.
set -euo pipefail
module="$(cd "$(dirname "$0")/../flutter_lab" && pwd)"
root="$module/.android/build.gradle"
marker='// TipStroke Android module configuration'
if ! grep -Fxq "$marker" "$root"; then
  cat >> "$root" <<'GRADLE'

// TipStroke Android module configuration
subprojects { sub ->
    if (sub.path == ':flutter_quick_video_encoder') {
        sub.pluginManager.withPlugin('com.android.library') {
            sub.androidComponents.finalizeDsl { dsl -> dsl.compileSdk = 36 }
        }
    }
    if (sub.path == ':flutter' || sub.path == ':app') {
        def plugin = sub.path == ':app' ? 'com.android.application' : 'com.android.library'
        sub.pluginManager.withPlugin(plugin) {
            sub.androidComponents.finalizeDsl { dsl -> dsl.defaultConfig.minSdk = 29 }
        }
    }
}
GRADLE
fi
