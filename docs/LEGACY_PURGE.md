# TipStroke cleanup before release

Quick adjustments and full-screen Tip Studio are now separate. The first removal is the old tip shelf. The last removal is native replay, once users can recover older work independently. Sections below record the audit baseline and status of each change.

I traced the Flutter routes at `35223a1`, checked the Android and Apple build inputs, and inspected the signed universal Android dev APK from `5185190`. All 189 Dart files in `lib/` are reachable through imports, exports or parts from `main.dart`. That tells us where to look for duplicate behavior inside live files. It does not show which code survives compilation.

## 1. Separate making a tip from using it

**Implemented** · Full-screen Studio, independent drawing pad resolution, replay across window changes and anchored quick adjustments. Tip Lab comparison and performance testing retain their existing entry points for now.

| Entry | Previous behavior | Destination |
| --- | --- | --- |
| Button between size and opacity | [TipControls](../lib/tip_controls.dart) → [rail callback](../lib/main.dart) → `_adjustTip(fromRail: true)` opens Studio for a library tip | Anchored quick adjustments with relevant presets, one or two controls and an Open Tip Studio shortcut |
| Tap the selected tip in the [expanded group](../lib/expanded_tip_groups.dart) again | Calls the same rail callback | Full-screen Studio for that tip, returning to the same group and scroll position |
| New, edit, duplicate or start from a template | [Library actions](../lib/tip_library_actions.dart) call the same sheet with different save rules | The same full-screen Studio with the correct save rules |
| Pen shortcut, pixel tip, eraser and retouch tools | Separate inline, sheet or Studio branches in `_adjustTip` | Make the shortcut open quick adjustments. Keep strength for tools that use it and keep eraser values independent |

**Original constraints.** [Studio](../lib/brush_library_panel.dart) uses a 78% sheet. [BrushTestPad](../lib/brush_specimen.dart) has a 68 logical pixel height and replays into a 216 × 60 surface shared in size with the thumbnail renderer. Merely enlarging the sheet would still leave a narrow, low-resolution pad.

**Layout checks.** Show the same tip on a tablet and phone. Try a large pad next to scrollable settings on wide screens and a pad pinned above settings on narrow screens. Size the pad's backing surface independently. Replay pressure, tilt and ink changes without touching the actual drawing or Undo. Keep Cancel, Done, Save copy and Replace default distinct. Preserve a draft across rotation, keyboard and split view.

**Quick adjustments.** Reuse [configurations](../lib/brush_configurations.dart). For Fire, try a preset, flame height and sparks. For a pencil, try pressure response. Avoid duplicating the two rail sliders. Keep long comparative tests in Studio. Decide whether quick adjustments also need a one-tap performance check after seeing the layout. [Tip Lab](../lib/brush_lab.dart) has a real two-tip comparison with replayable gestures. Preserve comparison inside Studio before retiring its separate route.

## 2. Finish the grouped picker and remove individual shortcuts

- In [main.dart](../lib/main.dart), the second eraser tap calls `_pickLibraryBrush(erasing: true)`. The old pen callback, a missing or hidden tip fallback and **Other library tools** also reach [BrushShelf](../lib/brush_shelf.dart). The pen button is currently suppressed. Give [TipGroupPicker](../lib/tip_group_picker.dart) an explicit drawing or erasing target. Share the catalog and layout, preserve separate choices, previews and adjustment history. Keep Stroke eraser in Tools.
- Move hide, restore, custom deletion, usage lists, comparison and batch testing out of the shelf. Keep the existing group editor, sharing, Studio, pack transfer, search and favorites. Check hidden tips, built-in pixel tools and the last visible tip before deleting both shelf layouts and their chooser state.
- [Toolbar pins](../lib/expanded_tip_groups.dart) still offers **Individual shortcuts**. [Preferences](../lib/brush_preferences.dart) still seed five individual pins, save pin history and support slot reassignment. Favorites, Custom and Experimental are filters today. Recent and Most used are shelf lists. Make automatic groups pinnable and initially unpinned. Preserve user group order, names, visibility and chosen representatives. Remove individual slots and their history without deleting tips or resetting the library.
- Test first and second taps, a six-tip page, changing groups while open, reordering within and across groups, returning from Studio, relaunch with old pins, and erasing without changing the drawing tip. Exercise dock, pen shortcut and missing-tip recovery on phone and tablet. Remove the fallback routes and replace tests that explicitly expect the old shelf.

## 3. Use one timeline for drawing, video and audio

There is one [TimelinePanel](../lib/timeline_panel.dart) with several competing sets of controls. The expanded video and audio lanes use [the new strip](../lib/media_lane.dart). Drawing over video and Precision trim still use older timing and scrub controls. [ClipStrip](../lib/clip_strip.dart) also appears inside [the separate video panel](../lib/video_panel.dart), which has its own playback, seek, split and duplicate operations.

1. Send Canvas actions, Layers, layer clip taps, import, and **Import and keyframes** into the bottom timeline with the proper clip selected. Keep canvas placement and keyframe editing available as focused tools.
2. Share selection and trim behavior. The older strip calls `placeAt`, while the newer one uses `positioned`. Test that moving selected clips leaves unselected clips alone. Preserve precision entry, uncovered gaps, drawing exposures, overlays, crossfades, source FPS, motion guides and undo.
3. Remove the second player and strip once those routes pass. Keep progress replay and export preview independent. Check two-frame loops, held drawings, range playback, sound tails, scrubbing, overlapping audio, MP4 sync and a rotated split window on device.

## 4. Other places where the app diverges

| Finding | Cleanup and verification |
| --- | --- |
| [Gallery Settings](../lib/gallery_page.dart) and **Gestures and pen** in the editor both open [gesture_panel.dart](../lib/gesture_panel.dart). It includes privacy, logs, import, export, drag format and recording defaults. Export destination also has a direct editor entry. | Give app settings one home with sections and let shortcuts open the relevant section. Keep [document settings](../lib/document_settings.dart) scoped to the drawing. Verify changes from both routes after restart. |
| [Artist ink](../lib/color_tools.dart) and [canvas background](../lib/document_settings.dart) share HSV primitives but assemble their own mode and harmony controls. [Vector editing](../lib/vector_editor.dart) has a separate hex entry. | Share color entry and validation. Keep per-target behavior for transparency, linked ink, tip accents and palette history. Test the same color across all targets and verify Cancel. |
| [The tip observer](../lib/tip_group_picker.dart) filters touch taps by motion, time and pointer count. [Editor panels](../lib/editor_panel.dart) use a dismissible barrier, and some settings use ordinary dialogs. | Test finger tap, drag, pinch, stylus and palm rejection first. Extend the gesture only to transient overlays after device testing. Protect text entry, edits and confirmations. |
| [DrawingAction.isPointerTool](../lib/tool_dock.dart) and the [onionPreview getter](../lib/sketch_timeline.dart) have no other references in the tree. Some apparently unused helpers, including `encodeMp4` and `openNativePackage`, have test callers. | Remove unused accessors separately. Retain the onion state. Move test conveniences to test support where appropriate. Update old screenshots, help, icon names and test expectations with each route change. |

## 5. Take conversion out of startup

The native converter **does not reconvert every drawing on every launch**. The gallery awaits several independent checks.

| When | Code and work |
| --- | --- |
| Gallery initialization | [GalleryStore.initialize](../lib/gallery_store.dart) checks for an earlier single Flutter drawing, `sketch.bin` or its backup, and the `original-lab-sketch` destination or discard record. This predates the gallery and is separate from Kotlin. |
| Before listing projects | [GalleryPage._migrateDrawings](../lib/gallery_page.dart) checks `native-gallery-migrated-v1`. A completed run returns there. First or failed runs can enumerate originals, stage copies and retry pending organization. A native launch route can also open a staged copy. |
| Preferences load | [Gallery width](../lib/gallery_layout.dart), [tips and input mappings](../lib/brush_preferences.dart), [swatches](../lib/color_tools.dart) and [canvas presets](../lib/canvas_presets.dart) have separate native lookups when keys or completion flags are missing. Some can recur when no native data exists. |
| Apple launch and historical playback | [AppDelegate](../ios/Runner/AppDelegate.swift) checks for a stale staging cache and registers native handlers. [Progress recording](../lib/progress_recording.dart) has separate historical replay paths. |

Measure cold launch to interactive gallery and drawing, with empty, migrated and interrupted libraries. Count actual file reads and host calls. Move old recovery into an explicit gallery import action, and retire startup probes and native preference lookups together. Test direct upgrades, cancelled recovery, damaged projects, duplicate imports, trash, vault and stacks. Never resurrect deliberately discarded copies. Keep originals intact. Current editable `.tipstroke` exchange uses [native_import.dart](../lib/native_import.dart) and [native_package.dart](../lib/native_package.dart). Preserve modern files, revision fallbacks and backup recovery.

## 6. Reduce what ships, then archive the reference code

- **Android.** The inspected APK was 65.79 MiB. Its DEX files defined 158 classes under `dev.tipstroke.core` and 491 under `androidx.ink`. The replay bridge was present. The old `DrawingSurface` and `RasterCanvasView` were absent. Across three ABIs, compressed `libink.so` entries accounted for 1.62 MiB, including 0.58 MiB for arm64. Active FFmpeg libraries accounted for about 23.29 MiB. These are component sizes. Measure actual savings with matching release builds before and after each removal.
- **Android boundary.** [Gradle](../android/app/build.gradle.kts) still compiles common Kotlin and replay code. Separate local diagnostics from replay. After recovery is independent, remove the bridge, Ink, unused core sources and plugin reflection together. Update [the APK check](../tools/check-flutter-apk.py), which requires the bridge today. [Reference modules](../legacy/README.md) for drawing and paint already sit outside the APK. Archiving them mainly reduces repository and CI work.
- **iOS.** [Runner](../ios/Runner.xcodeproj/project.pbxproj) links TipStrokeCore and compiles Swift files including `EffectControls.swift`, `SelectionTransformSession.swift`, `AnimationVideoExport.swift` and `RasterEditing.swift`. Trial-exclude unused editing and export code separately from readers. Check the release link map and archive size. Keep Pencil, file exchange, codecs and hosting.
- **Release check.** Follow the [native recovery tests](NATIVE_RETIREMENT.md). Reopen editable copies and verify full-resolution artwork, transparency, frame order, timing and media even when old replay fails. Keep fixtures before retiring old CI jobs. Report any historical replay capability that would be lost before removing it.

Each phase should finish with a route test from every entry point, a search for the retired widget and command names, and a fresh install plus an upgrade on the same saved library. Keep [the work board](WORK_BOARD.md) current so future changes use the surviving path.
