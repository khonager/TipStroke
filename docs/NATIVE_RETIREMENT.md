# Retiring the original mobile editors

## Status on 16 December 2026

The Android app builds without `:drawing-android`. Its eleven [compatibility files](../android/app/src/compat/kotlin/dev/tipstroke/drawing/android) cover local diagnostics and historical replay. The reference module also compiles those sources so its tests exercise the same implementation. Live recording, authoring, export service, canvas and native eraser remain in the reference module. The app compiles the common Kotlin sources from `legacy/core` and uses Ink rendering. No original editor sources were discarded.

The root Flutter app uses the Android Flutter Gradle plugin and the iOS Runner workspace. The separate `legacy/` Gradle project runs the native reference suites and builds the Apple framework. A minimal Dart entry point with the real Android host, media plugin and cached Flutter Gradle plugin passed debug assembly, lint and APK checks. The debug launcher is still `dev.tipstroke.app.MainActivity`.

Before the root migration both debug and unsigned release APKs passed the packaging check using existing Flutter AARs. The release dependency report excluded Ink authoring, input prediction and `:drawing-android`. Android lint, 274 Android unit tests and 90 core JVM tests passed. A fresh Flutter build, signed upgrade and physical device checks remain open. The local Dart 3.11.5 cannot resolve the pinned XML package and the Nix toolchain fetch timed out.

On iOS, staging now keeps the copied progress files even if building the optional Android replay fails. The damaged-index check in `ProjectExchangeTests.testStageEditableFlutterCopy` still needs Xcode verification.

**Ready for deletion** means a clean build can exclude the candidate sources and dependencies, pass the required checks, and upgrade directly from an old installation. Keep the reference sources through verification. Users must be able to skip intermediate releases.

## What must survive

1. **Required** — Users upgrading directly from either old editor can export the visible saved artwork at full resolution, even if optional history cannot play. Test PNG with transparency and every frame of animated artwork in order, preserving timing separately where needed. A thumbnail or one poster frame is insufficient. Leave originals untouched. Report missing content explicitly and offer any recoverable partial result separately.
2. **Preferred** — Keep the existing editable transfer first, including layers, masks, timing, media and gallery organization. Verify by reopening the exported `.tipstroke` and editing a layer. Use a rendered copy only as a clearly labeled fallback.
3. **Best effort** — Retain historical recording files where readable. Exact brush replay, old undo stacks and identical native controls are optional. Differences here alone do not block retirement. Record any lost capability before removing its implementation.

## What to keep, isolate and eventually remove

| Area | Proposed disposition | Proof required before exclusion |
| --- | --- | --- |
| Android and Apple hosts, Flutter plugins | Keep Flutter launch, stylus and Pencil events, rotation, memory warnings, incoming files, pickers, sharing, video codecs and OS services. Keep drawing decisions in Dart. | Installed apps pass real input, file exchange and media checks. |
| Android diagnostics | Move `LocalDiagnostics` into the host. Keep `TipStrokeApplication` and `FlutterDiagnosticsReceiver`. | Old logs still open and clear. Flutter errors, uncaught crashes, process exits and memory trims remain local, bounded and asynchronous. Test on a device as well as with `editor_log_test.dart`. |
| Android drawing UI and live input | First exclusion candidates include `DrawingSurface`, `RasterCanvasView`, brush pads, loupe, resize overlays, live prediction and authoring. | Shared canvas passes the workflow checks below. Compile without those classes and inspect the release APK for actual absence. |
| Android raster tools, tiles, effects, animation, selection, media and export | Exclude in small groups. Separate any helpers used by historical playback or interchange first. | Compare saved pixels, undo, playback and exported files. Retain the old reader and writer as test references until independent fixtures cover them. |
| Android historical playback | Isolate `LegacyRecordingBridge`, the reader and required V1 painters, caches, textures, Ink rendering and model types. Split recording creation from reading in `ProcessRecording.kt`. | Check whether a small reader is worth keeping. Never require playback to export saved pixels. |
| iOS native tools and renderer | Trial exclusion of UI, editing, effects and export code separately from document decoding. Keep the Swift host and migration path. | Build the reduced app target and upgrade real UIKit projects. Native tests may still need a separate reference target. |
| Kotlin Multiplatform `:core` | Remove unused editing contracts and algorithms from production last. Retain required document, brush, geometry, animation and replay semantics until each consumer is replaced. | Both hosts pass without the corresponding types. Unlink `TipStrokeCore` only after a clean Apple build and archive work without it. |
| Native tests and generators | Preserve independent reference outputs and move unique assertions into shared or host tests. | Every old assertion has a successor or a recorded reason it only tests retired internals. |

Before extraction, 100 of the 200 Kotlin files were tests. The host now compiles 11 of the original 54 Android drawing files, with the recorder split out. File counts do not measure installed size.

## Work in order

### 1. Capture the reference while both implementations are available

- [ ] Start with the existing [native transfer workflow](../.github/workflows/flutter-native-project-import.yml). Save its partial tile, translucent pixel and stacked animation packages with expected decoded pixels and metadata in a shared fixture directory. Preserve the reverse check that the original reader can open a Flutter export.
- [x] Move the frozen recording and PNG to [shared fixtures](../test/fixtures/recording). Both match the originals byte for byte. Flutter and Android tests use the shared location.
- [ ] Add native-generated recordings for versions 2 and 3, portable fallback, mixed Apple/Android progress, and incomplete or damaged data.
- [ ] Capture a UIKit library with stacks, photo masks, timed media and progress. Record original file hashes, IDs, layer and frame order, tile pixels, media bytes and replay checkpoints. Use synthetic drawings. Keep expected outputs independent of the replacement.
- [ ] Preserve the preset JSON, graphite texture, custom brush pack and stamp coverage checks from `FlutterCatalogTest` and the brush reference workflow. Record how to regenerate and compare them. Keep a reproducible native reference build for device comparisons.
- [ ] Record release sizes by ABI, launch to first drawable frame, peak memory, save/reopen time, pen latency and dropped frames on the same hardware before and after each trial. Compare the current Flutter release for build changes and the last native editor for behavior.

### 2. Prove Android can run without the old editor

- [x] Compile diagnostics and the replay reader in the Android host independently of the reference editor.
- [ ] Exercise the installed release through `android_progress.dart` → `TipStrokeMediaPlugin.java` → `LegacyRecordingBridge`. Java uses reflection, so a successful compile can hide a missing class. Check info, seek, frame rendering, close, reopen and progress export. Preserve private path checks and background execution.
- [x] Remove authoring and motion prediction from the host dependency graph. Retain the renderer used by `ProcessReplay`.
- [x] Keep JNI eraser tests in the reference module. Require the bridge and diagnostics in APK checks and reject the native eraser library and original editor classes.
- [x] Inspect DEX definitions, packaged libraries and release dependencies.

### 3. Prove iOS can migrate without the old editor

- [ ] Trace `AppDelegate.swift` → `ProjectStore` and `GalleryStacks` → `ProjectExchange.stageFlutterCopy`. Staging loads and exports the document. Isolate that read path before excluding Swift tools or raster helpers. Preserve stack reconciliation, cache cleanup and Retry.
- [ ] Test `AndroidProcess.prepareFlutterReplay` with an empty cache and a warm cache. iOS prefers portable recordings, Android tries the original first. Preserve fallback, file limits, staging and error behavior. Compare decoded first, middle and last frames plus each supported action type against the reference for that host.
- [ ] Replace remaining framework calls one group at a time. Build iPhone and iPad from a clean checkout without stale frameworks. Verify simulator tests, device archive, app launch and upgrade before changing the normal Xcode and Codemagic paths.

### 4. Close parity gaps and measure improvements

Use [all workflow rows](FLUTTER_PARITY.md#checks-for-each-workflow) as the checklist for every exclusion. Record the reference build, candidate commit, device, test or capture, observed differences and verdict per row. Mark untested behavior open. Compare preview, confirm, cancel, undo, redo and cold reopen. Matching two Flutter hosts alone cannot prove native parity.

| User outcome | Starting checks in test | Required comparison |
| --- | --- | --- |
| Open and keep old artwork | native_import, native_copy_paint, native_timeline_package, gallery_transfer | Direct upgrade and interrupted retry produce one editable copy. Preserve original bytes, existing edits, stack order, Trash and vault placement. Round-trip 256 px native tiles through 128 px Flutter tiles including edges and alpha. |
| Draw with the same control | stylus_input, stylus_hover, recorded_brush_scene, brush_exchange | Physical S25 and Apple Pencil checks for latency, pressure, tilt, palm rejection, buttons, eraser, hover and quick strokes. Compare brush defaults and custom imports. |
| Edit without surprises | layers, selection_edits, selection_mesh, photo_mask_frames, fill_edges, raster_adjustments | Compare masks, clipping, blending, transforms, fill boundaries and undo on sparse and dense drawings. Verify phone and tablet controls in both orientations. |
| Replay and share | apple_progress, progress_replay, progress_export, timeline, video_clip, artwork_export | Exercise real bridges beyond mocks. Verify frame order, timing, audio sync where supported, transparent PNG, GIF, MP4 and editable exchange on both phones. |
| Stay responsive | brush_performance, large_dab, tile_renderer, sketch_store | Repeat 1K–8K work on the same device and settings. Check memory pressure, bounded history, incremental saves and frame times. No full-layer copies per stroke or input-thread I/O. |

Require untouched originals and exact lossless artwork fixture pixels. Treat replay comparisons as informational. For hardware-dependent rendering or lossy codecs, document the reference variation and acceptance limits before comparing. Investigate reproducible regressions before proceeding. Target a smaller release, faster first stroke and smoother large brushes. Report measured changes separately. Keep improvements to new brushes out of historical replay.

### 5. Rehearse removal and stop for review

- [ ] Run `./tipstroke test`, `./tipstroke check`, `./tipstroke brushes` and `./tipstroke ios-test both` on their supported hosts for the baseline. Run equivalent checks in the reduced build, including signed upgrades, real file exchange and Linux open/save. Keep reference tests separate from the reduced production build.
- [ ] Rehearse a clean checkout with candidate directories absent. Check Gradle settings, `tipstroke`, APK checks, Android, brush, import and multiplatform workflows, `tools/build-ios-shared.sh`, `tools/generate-ios-project.py`, Codemagic and build docs. Verify no hidden fixture paths, generated assets or cached framework dependencies remain.
- [ ] Publish the proposed deletion list for review in this document with evidence for each group, remaining compatibility dependencies and measured gains. Keep groups needed for required outcomes until they pass. Roll back by restoring the normal build graph and discarding trial artifacts. Never require users to convert or overwrite originals.

**Next task** — Verify the damaged-index staging test on macOS and build the full Android APK with the pinned SDK. On each host upgrade a known layered project with damaged optional history. Export full-size PNG, reopen the editable copy and repeat with animation. Confirm intact originals and report missing content. Test Flutter replay copying separately from playback.
