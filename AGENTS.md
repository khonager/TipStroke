# TipStroke agent guide

TipStroke is a local-first drawing app for Android and iOS. Optimize for “open canvas → draw”: keep the canvas dominant and permanent controls minimal.

## Non-negotiables

- The shared mobile editor in `flutter_lab` owns the gallery, input interpretation, brush engine, editable document and user-facing controls. Implement product changes and regressions here once for both hosts. Keep per-sample drawing out of widget rebuilds.
- The original Jetpack Ink and UIKit editors remain available for opening old drawings, editable-copy migration and comparison. Permanent paint lives in sparse raster tiles.
- `:core` stays free of Android, Compose, Bitmap, MotionEvent, and Jetpack Ink types.
- Raster tile sizes belong to each storage format (128 px in Flutter, 256 px in the native format). Never copy a full canvas/layer per stroke, redraw all tiles per sample, block the input thread on I/O, or keep unlimited history.
- Layer/document IDs and schema versions are stable extension points for future vector layers, masks, and animation. Do not implement those features speculatively.
- No accounts, network dependency, telemetry, ads, or cloud requirement.

## Modules

- `flutter_lab/`: shared Dart gallery, drawing surface, project storage, native interchange and device plugin adapters.
- `:core`: Kotlin Multiplatform document/layer/brush models, transforms, tile math, drawing contracts, undo concepts (`commonMain` / `commonTest`; JVM and iOS targets).
- `:shared-ui`: Compose Multiplatform controls using core contracts; no native drawing implementation or per-sample pointer state.
- `:drawing-android`: stylus routing, Jetpack Ink authoring, sparse Android bitmap tiles, compositing, gestures.
- `:app`: lifecycle and minimal Compose controls around the native surface.
- `ios/`: native iPhone/iPad canvas and platform adapters, linked to `:core`/`:shared-ui` through `TipStrokeShared.framework`, with local persistence and Xcode tests. See `docs/IOS.md`; builds run in Codemagic or macOS/Xcode.

## Commands

```sh
./gradlew assembleDebug
./gradlew test
./gradlew lint
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

Update the relevant document in `docs/` whenever architecture, input behavior, brush semantics, performance constraints, project format, or roadmap changes.

## Shared feature development

- Use existing Kotlin document contracts when working on legacy interchange. Preserve each original native drawing when opening its editable Flutter copy.
- Limit platform adapters to device capabilities and OS integration. Exercise the shared document and renderer in Flutter tests and verify installation, persistence, real file exchange and native plugins on each mobile host.
- Apple CI uses JDK 17, Xcode 27.0 on Codemagic and GitHub Actions, and `-Ptipstroke.appleOnly=true`; no Android SDK is needed for that build path.
