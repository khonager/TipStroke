# TipStroke cleanup before release

**Approved changes** · Keep selection and sorting in the original view with the same previews. Use Settings sections, full color controls with expandable history, and comparison inside Tip Studio. Preserve Flutter drawings, settings upgrades and editable file exchange. Retire the separate native migration routes.

The audit below records the starting point. The current storage and host boundary is documented in [Flutter upgrades](NATIVE_RETIREMENT.md).

I traced the Flutter routes at `35223a1`, checked the Android and Apple build inputs, and inspected the signed universal Android dev APK from `5185190`. All 189 Dart files in `lib/` are reachable through imports, exports or parts from `main.dart`. That tells us where to look for duplicate behavior inside live files. It does not show which code survives compilation.

## 1. Separate making a tip from using it

**Implemented** · Full-screen Studio, independent drawing pad resolution, replay across window changes and anchored quick adjustments. Compare opens in Tip Studio with the current draft.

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

## 4. Shared UI

Group pinning, membership, visibility and ordering use the real tip previews. Layers and media retain their previews during reordering. Gallery sorting and grouping preview changes on the original drawing grid. Settings opens a compact section overview in the gallery and the gesture section from the editor shortcut. Color modes stay available with history folded away. Polygon points stay in document coordinates during a pinch. Keep single-tap dismissal and the existing icon toggles.

The unused `isPointerTool` and `onionPreview` accessors were removed. Onion state and the package and codec helpers with test callers remain.

## 5. Flutter upgrades

The gallery imports explicit project packages and reads current and earlier Flutter saves. Host migration routes and preference probes are retired. See [the upgrade contract](NATIVE_RETIREMENT.md).

## 6. Build boundary

The [Android host](../android/app/build.gradle.kts) keeps local diagnostics and drops Ink, the Kotlin models and historical replay. The [Apple host](../ios/Runner/AppDelegate.swift) keeps Flutter, Pencil, file exchange and device integration. The Xcode target excludes the previous editor, its framework and its Swift packages. Reference code is [archived separately](../legacy/README.md).

The signed universal Android dev APK at `a2ff813` was 66,573,677 bytes, down from 68,808,880 bytes at `834ff8c`. Both release checksums matched. The newer package contained zero class definitions for the Kotlin core, AndroidX Ink or the historical recording bridge and no `libink.so`. The integrated iOS build also passed. Check upgrades on devices before release.
