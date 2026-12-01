# Shared mobile editor

New development on this branch uses a single Dart editor for Android and iOS. Both use the same brush engine, project storage and gallery. The existing native editors can open original projects and hand independent editable copies to Flutter. Linux uses the Android package. See the [migration build](FLUTTER_LAB.md).

## Original Kotlin and native editors

The original design targeted one set of product rules, project formats and editor controls,
with native latency-sensitive drawing surfaces. Kotlin Multiplatform shares
logic; Compose Multiplatform shares UI. Neither requires pointer samples to
pass through Compose state.

Android tablets remain the physical pen performance reference. Linux runs the Android APK through the emulator and scrcpy. XP-Pen on NixOS is the first drawing-pad validation target.

## Current integration

- `:core/src/commonMain` contains document/layer/brush models, geometry, tile
  math, selection transforms, stamp paths and timeline logic. Its existing tests
  live in `commonTest`. Android consumes the JVM output. Apple
  targets are `iosArm64`, `iosSimulatorArm64`, and `iosX64`.
- Core no longer uses Java UUID, time or math APIs. UUID strings keep their
  standard representation; document model timestamps use `kotlin.time.Instant`.
  On-disk manifests and schema versions are unchanged by this migration.
- `:shared-ui` contains the precision sliders and blend-mode picker. Android
  uses these controls, including logarithmic size travel and numeric step buttons. Android-only color-drop interactions
  and native preview surfaces remain in `:app`.
  Vertical slider drawing and hit testing now use identical density-scaled
  endpoints, with portable regression tests at 1× through 3× display density.
- The Swift app now links `TipStrokeShared.framework` from `:shared-ui`, exporting
  `:core`. Xcode builds it automatically before Swift compilation. Shared color
  controls, precision sliders, blend-mode UI and basic brush rules are live iOS
  integrations; UIKit remains the canvas and gallery host.
- Android's full color picker and brush-package codec moved to common source sets.
  Android retains thin palette/persistence/stream adapters. Both applications consume
  the same package validation, preset curves and color-control implementation.
- Shared `BrushTip` coverage now drives both Android and native iOS stamp rendering.
  Swift uses core quick-shape recognition and exposure-based timeline playback.
  The saved-palette state/control implementation is shared; each host supplies storage.
  UIKit handles selection, image masks, brush previews, cel editing, media and process
  playback. Both hosts read portable project archives. See `IOS.md` for renderer
  differences and device validation.
- `AppleEditorBridge` sends coarse settings to Swift. It never sees UITouch or
  pixel buffers. NativeBrush snapshots freeze a stroke's settings while UIKit
  applies shared pressure/tilt math and native sparse-tile painting.
- `-Ptipstroke.appleOnly=true` permits Apple builds without an Android SDK. CI
  checks shared simulator tests and the integrated app; Codemagic runs both iPhone
  and iPad UI flows and builds device artifacts. See [iOS scope](IOS.md).

## Platform validation

The same Dart brush, document and gallery code runs in both mobile hosts. Keep testing the shared editor against original projects, archived brush presets and recorded input. The original editors remain available through the native gallery for editable-copy migration.

On Linux, use `./tipstroke laptop` to validate the Android APK, document persistence and resizing. Check pressure, tilt, eraser buttons, coordinate mapping and cancellation on a physical pad with the chosen host-to-emulator input path. [Linux packaging](LINUX.md)

## Verification

```sh
./tipstroke check
./gradlew :core:compileCommonMainKotlinMetadata :shared-ui:compileCommonMainKotlinMetadata
# macOS + Xcode (also configured in the Shared Kotlin checks CI workflow):
./gradlew -Ptipstroke.appleOnly=true :core:iosSimulatorArm64Test :shared-ui:iosSimulatorArm64Test
./gradlew -Ptipstroke.appleOnly=true :shared-ui:linkReleaseFrameworkIosArm64
./tipstroke ios-test
```

Apple builds cannot be validated on Linux. The configured macOS CI job must
pass before treating the Apple artifacts as verified. Continue physical-device
checks for latency, stylus pressure/tilt, memory and wet/final stroke handoff.

## Linux emulator graphics

The Android emulator requests host graphics, with an explicit software fallback
through `TIPSTROKE_EMULATOR_GPU=swiftshader`. Nix launches expose the system's
graphics-driver data path so ICD discovery can find the installed driver,
including NVIDIA, without hardcoding Mesa or a specific GPU. Installing a
working host driver is the responsibility of the OS, not the app launcher.

Before claiming NVIDIA validation, test launch, continuous strokes, undo,
pan/zoom, export and window resize on NVIDIA hardware under both X11 and
Wayland. Also test moving across displays at 100%, 125%, 150% and 200% scaling.
An AMD result does not establish NVIDIA performance or compatibility.
