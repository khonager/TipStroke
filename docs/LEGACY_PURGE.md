# TipStroke cleanup before release

**Approved changes** · Keep selection and sorting in the original view with the same previews. Use Settings sections, full color controls with expandable history, and comparison inside Tip Studio. Preserve Flutter drawings, settings upgrades and editable file exchange. Retire the separate native migration routes.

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

**Implemented** · Drawing and erasing now use [one picker](../lib/tip_group_picker.dart) and [one library menu](../lib/tip_library_actions.dart). The old sheet, individual pin slots and replacement history are removed. Each group can contribute one preview. Automatic groups start unpinned. The eraser keeps independent adjustments, usage and page state. Stroke eraser stays in Tools.

[Picker tests](../test/tip_group_picker_test.dart) cover group editing, defaults, paging and gestures. [Eraser tests](../test/eraser_tip_test.dart) cover imported photo masks and returning to the drawing tip. [Upgrade tests](../test/brush_library_test.dart) check group visibility, favorites and old slot data. Check physical tablet placement and stylus behavior on device.

## 3. Use one timeline for drawing, video and audio

**Implemented** · Canvas actions, Layers, layer clip taps and imports open [the bottom timeline](../lib/timeline_panel.dart). Drawing over video uses the same transport, FPS button, preview row and hold handle as animation. The video-specific coverage marks and precision timing dialog remain available. [Media editing](../lib/media_lane.dart) owns the only clip strip. Pausing mid-drag enables source-frame stepping and moving away from a handle reduces sensitivity. Preview edits commit once and cancel without changing history.

[Clip tools](../lib/video_panel.dart) handle media import, overlays, placement, keyframes, clip time and crossfades. The secondary player, clip chooser and separate Precision trim row were removed. The [route tests](../test/video_routes_test.dart) open the editor, import an image, enter clip tools and return through Layers. [Media coverage](../test/media_coverage_test.dart) tests gaps, fractional holds and seeking. Check audio sync, physical pinch, split screen and stylus cancellation on mobile hardware.

## 4. Other places where the app diverges

| Finding | Cleanup and verification |
| --- | --- |
| [Gallery Settings](../lib/gallery_page.dart) and **Gestures and pen** in the editor both open [gesture_panel.dart](../lib/gesture_panel.dart). It includes privacy, logs, import, export, drag format and recording defaults. Export destination also has a direct editor entry. | Give app settings one home with sections and let shortcuts open the relevant section. Keep [document settings](../lib/document_settings.dart) scoped to the drawing. Verify changes from both routes after restart. |
| [Artist ink](../lib/color_tools.dart) and [canvas background](../lib/document_settings.dart) share HSV primitives but assemble their own mode and harmony controls. [Vector editing](../lib/vector_editor.dart) has a separate hex entry. | Share color entry and validation. Keep per-target behavior for transparency, linked ink, tip accents and palette history. Test the same color across all targets and verify Cancel. |
| [The tip observer](../lib/tip_group_picker.dart) filters touch taps by motion, time and pointer count. [Editor panels](../lib/editor_panel.dart) use a dismissible barrier, and some settings use ordinary dialogs. | Test finger tap, drag, pinch, stylus and palm rejection first. Extend the gesture only to transient overlays after device testing. Protect text entry, edits and confirmations. |
| [DrawingAction.isPointerTool](../lib/tool_dock.dart) and the [onionPreview getter](../lib/sketch_timeline.dart) have no other references in the tree. Some apparently unused helpers, including `encodeMp4` and `openNativePackage`, have test callers. | Remove unused accessors separately. Retain the onion state. Move test conveniences to test support where appropriate. Update old screenshots, help, icon names and test expectations with each route change. |

## 5. Take conversion out of startup

The gallery now scans for older native drawings only on request. The earlier Flutter drawing and preference probes are separate decisions.

| When | Code and work |
| --- | --- |
| Gallery initialization | [GalleryStore.initialize](../lib/gallery_store.dart) checks for an earlier single Flutter drawing, `sketch.bin` or its backup, and the `original-lab-sketch` destination or discard record. This predates the gallery and is separate from Kotlin. |
| Import → Recover older drawings | [GalleryPage](../lib/gallery_page.dart) checks for existing copies in Drawings, Trash, the vault and deletion records. It resumes incomplete organization, preserves sources and supports retry. The native launch route still opens a specific staged copy. |
| Preferences load | [Gallery width](../lib/gallery_layout.dart), [tips and input mappings](../lib/brush_preferences.dart), [swatches](../lib/color_tools.dart) and [canvas presets](../lib/canvas_presets.dart) have separate native lookups when keys or completion flags are missing. Some can recur when no native data exists. |
| Apple launch and historical playback | [AppDelegate](../ios/Runner/AppDelegate.swift) checks for a stale staging cache and registers native handlers. [Progress recording](../lib/progress_recording.dart) has separate historical replay paths. |

Measure cold launch to interactive gallery and drawing, with empty, migrated and interrupted libraries. Count actual file reads and host calls. Review remaining startup probes and native preference lookups separately. Test direct upgrades, cancelled recovery, damaged projects, duplicate imports, trash, vault and stacks. Never resurrect deliberately discarded copies. Keep originals intact. Current editable `.tipstroke` exchange uses [native_import.dart](../lib/native_import.dart) and [native_package.dart](../lib/native_package.dart). Preserve modern files, revision fallbacks and backup recovery.

## 6. Reduce what ships, then archive the reference code

- **Android.** The inspected APK was 65.79 MiB. Its DEX files defined 158 classes under `dev.tipstroke.core` and 491 under `androidx.ink`. The replay bridge was present. The old `DrawingSurface` and `RasterCanvasView` were absent. Across three ABIs, compressed `libink.so` entries accounted for 1.62 MiB, including 0.58 MiB for arm64. Active FFmpeg libraries accounted for about 23.29 MiB. These are component sizes. Measure actual savings with matching release builds before and after each removal.
- **Android boundary.** [Gradle](../android/app/build.gradle.kts) still compiles common Kotlin and replay code. Separate local diagnostics from replay. After recovery is independent, remove the bridge, Ink, unused core sources and plugin reflection together. Update [the APK check](../tools/check-flutter-apk.py), which requires the bridge today. [Reference modules](../legacy/README.md) for drawing and paint already sit outside the APK. Archiving them mainly reduces repository and CI work.
- **iOS.** [Runner](../ios/Runner.xcodeproj/project.pbxproj) links TipStrokeCore and compiles Swift files including `EffectControls.swift`, `SelectionTransformSession.swift`, `AnimationVideoExport.swift` and `RasterEditing.swift`. Trial-exclude unused editing and export code separately from readers. Check the release link map and archive size. Keep Pencil, file exchange, codecs and hosting.
- **Release check.** Follow the [native recovery tests](NATIVE_RETIREMENT.md). Reopen editable copies and verify full-resolution artwork, transparency, frame order, timing and media even when old replay fails. Keep fixtures before retiring old CI jobs. Report any historical replay capability that would be lost before removing it.

Each phase should finish with a route test from every entry point, a search for the retired widget and command names, and a fresh install plus an upgrade on the same saved library. Keep [the work board](WORK_BOARD.md) current so future changes use the surviving path.
