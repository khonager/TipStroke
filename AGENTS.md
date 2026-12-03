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
- `:app` embeds the Flutter module, Android plugins and the original Compose editor.
- `ios/` embeds the Flutter module and Apple plugins alongside the original UIKit editor. The original host links `TipStrokeShared.framework` for Kotlin compatibility. See [iOS builds](docs/IOS.md).

## Commands

```sh
./tipstroke build
./tipstroke install
./tipstroke test
./tipstroke check
./tipstroke laptop   # Linux, using the Android build
./tipstroke ios      # macOS, using the Flutter workspace
./tipstroke ios-test
```

Use these entry points for the shared editor. Plain Gradle builds of `:app` provide the original Android editor for compatibility work.

Update the relevant document in `docs/` whenever architecture, input behavior, brush semantics, performance constraints, project format, or roadmap changes.

Keep the canonical board on `followup/flutter-canvas-controls` in `docs/WORK_BOARD.md` current when active milestones, release verification or blockers change. Bundle updates with the work.

## Shared feature development

- Use existing Kotlin document contracts when working on legacy interchange. Preserve each original native drawing when opening its editable Flutter copy.
- Limit platform adapters to device capabilities and OS integration. Exercise the shared document and renderer in Flutter tests and verify installation, persistence, real file exchange and native plugins on each mobile host.
- Apple CI uses JDK 17, Xcode 27.0 on Codemagic and GitHub Actions, and `-Ptipstroke.appleOnly=true`; no Android SDK is needed for that build path.
