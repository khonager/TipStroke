# TipStroke agent guide

TipStroke is a local-first drawing app for Android and iOS. Optimize for “open canvas → draw”: keep the canvas dominant and permanent controls minimal.

## Non-negotiables

- The shared mobile editor in `lib/` owns the gallery, input interpretation, brush engine, editable document and user-facing controls. Implement product changes and regressions here once for both hosts. Keep per-sample drawing out of widget rebuilds.
- Keep the Flutter gallery and its existing projects intact during upgrades. Support Flutter-to-Flutter preference upgrades. Do not reintroduce Kotlin or Swift gallery conversion. Permanent paint lives in sparse raster tiles.
- `:core` stays free of Android, Compose, Bitmap, MotionEvent, and Jetpack Ink types.
- Raster tile sizes belong to each storage format (128 px in Flutter, 256 px in the native format). Never copy a full canvas/layer per stroke, redraw all tiles per sample, block the input thread on I/O, or keep unlimited history.
- Layer/document IDs and schema versions are stable extension points for future vector layers, masks, and animation. Do not implement those features speculatively.
- No accounts, network dependency, telemetry, ads, or cloud requirement.

## Tips and tools

Every tip offered in the library or an eraser picker must be reproducible in Tip Studio using the same engine and settings. If a new brush behavior needs additional controls, expose them in Studio and test the saved tip. Operations on document content, such as deleting an entire recorded stroke, belong in Tools. Use the shared drawing tip catalog for erasing. Keep eraser adjustments independent.

Before extending a picker, timeline, setting or native recovery path, check the [cleanup plan](docs/LEGACY_PURGE.md). Keep new features in the grouped tip picker and shared bottom timeline. When retiring a route, test every entry point, including eraser, Layers, shortcuts and imports.

## Preserve the app design

Use the current Flutter editor and gallery as the visual reference unless the user asks for a design change. Before adding a control, find the closest existing equivalent and reuse its component or theme. For on-canvas controls, start with `lib/editor_chrome.dart` and use `ChromeIsland` for grouped overlays such as the page navigator. Match the shared surface opacity, border, corner radius, text and icon styles, and spacing. Use `tipStrokeTheme` for dialogs and menus.

Apply this visual standard to design previews as well as new and revised UI across the app. In the editor, compare floating controls directly with the tip toolbar, Export and Layers. Keep the same subtle, lighter outline around every filled floating surface, including the animation timeline, in every size and state. Reuse the default `ChromeIsland` surface and border together so opacity, corner treatment and edge contrast stay consistent. Keep icons consistent in size and stroke weight, and use `canvasAccent` for coral selection highlights. Check that the outline remains visible and unclipped over both light and dark artwork.

Review new controls next to the existing ones on the rendered screen. Check contrast and opacity over both light and dark artwork, and check placement and accessibility on narrow and wide layouts and with large text. Keep the canvas dominant. Selection, pinning and ordering happen in the original view with its real previews and scroll position. Avoid separate management dialogs or substitute lists.

For editor layout changes, run `./tipstroke test test/tablet_panels_test.dart` and extend it for new panels. Check portrait and landscape host windows through all four physical turns, including large text and a centered Android caption. Compare the rendered bounds of each open panel and its settings against the tip dock, header and other controls. Verify the actions remain tappable and the caption leaves no unused strip when the header fits around it.

## Modules

- `lib/`, `test/` and `plugins/`: shared Dart gallery, drawing surface, project storage, native interchange and device plugin adapters.
- `legacy/core/` (`:core`): Kotlin Multiplatform document/layer/brush models, transforms, tile math, drawing contracts, undo concepts (`commonMain` / `commonTest`; JVM and iOS targets).
- `legacy/drawing-android/` (reference tests only): stylus routing, Jetpack Ink authoring, sparse Android bitmap tiles, compositing, gestures.
- `android/app/` launches the Flutter app and compiles historical replay support.
- `ios/Runner/` launches Flutter and the Apple plugins. The host links `TipStrokeCore.framework` for legacy project and replay compatibility. See [iOS builds](docs/IOS.md).

## Commands

```sh
flutter pub get
flutter run
./tipstroke build
./tipstroke install
./tipstroke test
./tipstroke legacy-test
./tipstroke check
./tipstroke linux    # native Flutter Linux desktop
./tipstroke laptop   # Linux, using the Android build
./tipstroke ios      # macOS, using the Flutter workspace
./tipstroke ios-test
```

Use these entry points for the shared editor.

Update the relevant document in `docs/` whenever architecture, input behavior, brush semantics, performance constraints, project format, or roadmap changes.

Keep the canonical board on `unstable` in `docs/WORK_BOARD.md` current when active milestones, release verification or blockers change. Bundle updates with the work.

For editable stroke or material brush work, read `docs/EDITABLE_STROKES.md` on `unstable` before starting. Update the current milestone, evidence, open questions and next concrete task there with the work so another session can resume.

## Shared feature development

- Use existing Kotlin document contracts when working on legacy interchange. Preserve each original native drawing when opening its editable Flutter copy.
- Limit platform adapters to device capabilities and OS integration. Exercise the shared document and renderer in Flutter tests and verify installation, persistence, real file exchange and native plugins on each mobile host.
- Apple CI uses JDK 17, Xcode 27.0 on Codemagic and GitHub Actions, and `-Ptipstroke.appleOnly=true`; no Android SDK is needed for that build path.
