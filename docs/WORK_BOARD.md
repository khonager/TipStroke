# TipStroke work board

**Tools → Stroke eraser** · [Recent marks](EDITABLE_STROKES.md) can be removed by touch or sweep in drawings and animations. Verify accuracy and replay latency on a physical tablet. Regular erasing now uses the drawing tip library. Check migrated tip sizes on device. Longer disk-backed history remains open.

**In-place controls** · Clipping uses existing layer rows. Blend scrubbing isolates the selected mode. Layers, video clips, overlays, tip categories and drawing tips stage order changes in their existing panels. Verify clipping and arranging in a narrow split view on device.

**Layer groups** · Drag a folder heading as a unit or drop between members at the indicated line. [Tests](../test/layer_group_controls_test.dart) cover collapse, insertion, retained opacity and undo.

**Android dev build** · [The signed APK build](https://github.com/khonager/TipStroke/actions/runs/50583009365) hit HTTP 429 on Kotlin coroutines 1.8.1. Android project repositories now prefer Google's Central mirror for Kotlin and kotlinx on GitHub Actions. Check assembly, lint, signature verification and the rolling dev release on the next unstable push.

**Animation and recovery** · Expanded drawing timelines support exposure widths, temporary loops and manual frame rates with presets. Export includes a scaled preview. Save failures offer retry and editable copy. [Regression coverage](../test/animation_review_test.dart) includes a blocked write, newer manifest, unavailable tiles, GIF repeat and mixed book export. [Store checks](STORE_CHECKS.md) track outstanding physical device, native exchange, signed distribution and policy verification.

**Tablet split view** · The editor recognizes the HyperOS three-dot handle in split and full-screen windows. [Resize tests](../test/split_window_header_test.dart) cover compact groups, side insets, mode changes and late responses. Confirm on a Xiaomi Pad while dragging the split divider.

**Tablet controls** · The header now sits beside the full-height brush rail. [Layout tests](../test/editor_chrome_test.dart) cover a 1152 × 720 window at 1.6× text scale. Verified Back, Export, the top window handle, the bottom tool margin, opening both sliders and the placement of Drawing tools, Colors and Layers on a Xiaomi Pad 6 with ADB.

**Tip groups** · The [dock picker](BRUSH_LIBRARY.md#sort-and-hide-tips-on-this-device) remembers pages during editing and saves each category’s selected tip. [Tests](../test/tip_group_picker_test.dart) cover selection, paging, input and persistence. Check pen and finger interaction on a physical tablet.

**Image retouching** · [Blur and Pixelate](INPUT.md#blur-and-pixelate) work on paint and images with separate size and strength settings. [Filter tests](../test/retouch_filter_test.dart) cover selection boundaries, transparency, cancellation and photo recovery.  [Smudge and Color Push](INPUT.md#smudge-or-push-colors-on-an-image) preserve the original source. [Tests](../test/photo_retouch_test.dart) cover undo, reopening, portable exchange, moving and resetting. Check stroke latency on large, heavily reduced images on mobile.

**Image transforms** · Pinches inside the image transform it. Starting outside navigates the canvas, with a floating pan control when the image nearly covers the screen. Quick fit also works behind editor panels. Move and crop reuse the image picture and a foreground picture for normal stacks with up to 512 foreground tiles. Clipping, complex blending and larger foregrounds keep the tile compositor. [Tests](../test/photo_motion_preview_test.dart) cover bottom-handle rotation, camera gestures, live opacity, cancellation, a single undo and foreground order. Next, measure drag latency on device with large imports.

**CI · Mobile builds** · Android CI runs shared and legacy tests independently of the debug build. Numbered stable releases require the test job. The rolling Android dev APK and unstable Linux channel publish independently of test results. Both still require lint and signature verification. The iPhone and iPad test jobs now build before booting the simulator. Check the [Android dev release](../.github/workflows/dev-release.yml), [simulator tests](../.github/workflows/flutter-lab-ios.yml) and [codec round trip](../.github/workflows/flutter-media-codecs.yml) on the next push for runner timings and results.

**Animation · Tablets** rotate the header and tool dock around stationary artwork. Expanded animation frames have a dedicated row. [Tablet tests](../test/tablet_timeline_test.dart) cover all four physical orientations, portrait windows, safe insets, enlarged text, frame selection, scrubbing and Motion guides. Verify the layout with a pen on a landscape-locked Android tablet and an iPad.

**Layers · Preview preferences** adds five backgrounds and a choice of whole canvas or artwork bounds. [Thumbnail tests](../test/layer_thumbnail_test.dart) cover rendered colors, sparse ink, rotation, cache reuse and saved preferences. [Panel tests](../test/layers_panel_test.dart) cover narrow layout and undo history. Check thumbnail contrast and scrolling on Android and iPad with densely painted layers.

**Fill · Tip and eraser drops** share the active-layer flood boundary with ColorDrop. The brush fits a single dab or stroke to the reached area. Manga screens sample the canvas grid directly. Pixel comparisons with drawn strokes cover all six presets and a custom repeat across tile seams. [Curved outline tests](../test/fill_curves_test.dart) compare 64 px closing against a manually sealed Ink outline and verify the temporary tip-to-tip cut. Optional gap review estimates the range from local spans and stroke widths (64 px ceiling), displays reached pixels as it scans, and holds a dashed marker on screen while the user navigates. The final choice commits one edit and restores the camera. [Magic wand](../test/smart_selection_test.dart) reuses the scan for connected selections with automatic edge cleanup, exact pixel mode and tap-to-toggle regions. [Tests](../test/tip_drop_test.dart) cover dock gestures, pencil texture, dither seams, mixed decisions, cancellation and undo. [Texture tests](../test/fill_texture_test.dart) cover closed and broken curves across all 15 bundled presets and three pixel tips, including Dither turns and openings across tile seams. Gap handling joins repeating marks in the temporary boundary. Breaks that resemble the pattern can still be missed. Next, check large textured drops and review dense line art with a pen on Android and iPad.

**Pen hover · Tip controls** · [Dock tests](../test/tip_dock_gesture_test.dart) cover moving pen hover during finger input and returning from Smudge or another tool by tapping any tip. On the Xiaomi Pad 6 running Android 14, ADB showed finger contacts after hover ended. During the sampled hover intervals neither the app nor the touchscreen event stream reported finger down. Check for device support for simultaneous pen and touch before further changes to Flutter gesture handling. The [pen button shortcuts](INPUT.md#shared-pen-hover) remain available.

**Animation · Motion guides and frame selection** supports recording a path, moving selected paint on an editable layer, previewing drawing positions at the chosen rate and deleting multiple frames in one undo. [Motion tests](../test/motion_guides_test.dart) cover preview pixels, timing, video, held drawings, undo and persistence. [Timeline tests](../test/timeline_ui_test.dart) cover range selection and frame gestures. Next, check pen alignment and video synchronization at each speed on Android and iPad and profile large selections. Selection motion currently translates one paint layer. Rotation, scaling and multi-layer moves remain open.

**Drawing progress · Background export.** The editor releases the canvas while encoding a fixed range of recorded steps. A widget test draws during a delayed GIF export and decodes the result. Private session exit cancels a pending private export. Verify concurrent drawing, MP4 performance and system pickers on Android and iOS. The OS can suspend the app when it leaves the foreground.

**Drawing progress · Custom duration** covers replay and gallery exports. Tests decode a 30-second GIF, inspect a 5-second PNG sequence and check both endpoints of compressed recordings. Local FFmpeg exports measured 5.000 and 30.000 seconds. Mobile codec checks now include a five-second export.

**Gestures and pen · One-stroke eraser** is optional. Tests cover restoring the previous tip, cancellation and keeping the preference across sessions.

**Tip Studio · [Fur and Fire](BRUSH_LIBRARY.md#fur-and-fire).** Seven configurations share two editable styles in Experimental. All groups similar factory variants, with individual entries retained in search and saved groups. Reviewed [light and dark strokes](fur-fire-tablet.webp) and narrow and wide Studio controls on Xiaomi 23043RP34G through ADB. Next, check pressure, large sizes and session edits with a physical pen on Android and iPad before promotion.

**Tip Studio · Factory templates.** Create tip → Start from brush now covers the full factory shelf and custom tips. Pixel is an editable style. The four retired material presets are removed from saved shelves. Independent copies remain available. The factory Glass tip has five finishes. Tests cover upgrades and rejection of retired IDs on import. Next, verify file picking and sharing on iOS.

**[Brush Lab](BRUSH_ENGINE.md#brush-lab) · S25 comparison ready.** Open Library → Experimental to try the three separate Soft Spray experiments in Brush Lab. Each remembers one independent stroke. Use Library actions → Brush Lab for a shared A/B stroke. The lab remains a permanent tool. Compare factory Soft Spray Original against CPU coverage and Shader. Repeat Curve and Sweep at 16, 96, 512 and maximum size, try a light pressure stroke on both papers and copy each result. Watch for banding, mismatched edges and first-use stalls. Production painting stays on the current path. Before adoption, measure sustained frame pacing at 60 and 120 Hz, memory, full layer compositing, pen-up, undo and replay on S25, Mi Pad and iPad.

**Rendering direction.** Allow very small numerical differences where the appearance matches. Target 120 Hz on capable hardware and 60 Hz elsewhere. Start with conservative device-adaptive graphics memory budgets when scaling beyond the fixed test pad. Use lower-resolution previews only as an imperceptible last resort. Keep the shader opt-in until verified. Next, profile sustained presentation, pen-up, actual memory and undo integration on hardware.

**Tip Studio · Configurations and Glass.** Compare existing brushes and saved variations before changing defaults. All presets remain available. Try Glass, Bubbles and Liquid Glass in Experimental. [Studio instructions](BRUSH_LIBRARY.md#configurations) cover saving and pinning. Next, review the candidate families below with users. Preserve IDs, custom copies, saved pins and replay compatibility if any eventually move into a restorable legacy group.

| Compare | Decision to test |
| --- | --- |
| Round, Ink | Do stabilization, taper and pressure warrant separate defaults? |
| Pencil, Textured Graphite, Graphite Block | Textured Graphite (formerly Jetpack Graphite) was the preferred writing sample. Use it as the visual reference when comparing grain and the point-to-side transition. |
| Airbrush, Hard airbrush, Soft Spray, Vellum | Check repeated low-flow buildup against single-pass coverage. |
| Calligraphy, Poster Nib, Needle Flex | Compare nib angle and pressure response. |
| Manga dots 10%, 30%, 50%, parallel shade, hatching, crosshatching | Try density and pattern selectors with fixed canvas registration. |
| Glass, Liquid Glass, Bubbles | Assess how closely one finish can match each silhouette and highlight. |
| Stardust, Confetti, Embers, Snowflakes, Tea Leaves, Driving Rain | Compare scatter and shape controls while keeping distinct artwork. |
| Split Reed, Dry Rake, Sashiko, Fishbone, Wave Screen, Diamond Mesh | Review spacing, texture and direction controls before grouping. |
| Rain Ripples, Echo Rings, Sea Foam | Compare ring spacing, dispersion and overlap. |

Keep Pixel pencil, Pixel line and Dither distinct while their drawing rules differ. Use artist feedback for individual decisions. No formal promotion checklist. Once comparisons are complete, aim to bring Bubbles and Liquid Glass together as Glass configurations. Retired tips belong in a hidden, restorable Legacy collection. The six older drawing modes have been removed from the chooser, Brush Lab and factory benchmarks. Older strokes retain their original rendering.

**Samples · Built-in gallery stack.** [Eight editable projects](SAMPLE_DRAWINGS.md) open on demand. [Gallery tests](../test/sample_drawings_test.dart) cover saving copies, replacement, deletion and restoration. On mobile, verify GIF and video playback and turn both books in their respective reading directions.

**Pen buttons · Xiaomi Pad 6 verified.** The owner confirmed both Smart Pen buttons and volume sizing while drawing and hovering with the sliders visible. Simultaneous finger sizing passed widget tests and needs device verification. Android now recognizes separate built-in Mi Pad page keys and legacy stylus motion bits. Other key-emitting pens can use Assign tablet button. Apple Pencil double-tap and completed Pencil Pro squeeze follow iPadOS by default, with optional local overrides. Run the [pen checklist](TESTING.md#xiaomi-pad-6--smart-pen-manual-checklist) on iPad.

**Drawing progress · Storage.** Lossless replay compression and reuse of identical tiles reduced the two measured fixtures by 36% and 81%. Check device write latency on large textured work.

**Drawing progress · Continuous recording.** Default recording keeps all saved steps. A 100 MB warning on Canvas actions and Replay drawing progress can be dismissed until the size doubles. Global defaults and drawing overrides support pausing at a limit or disabling capture without pruning. A [previous-version package test](../test/replay_compatibility_test.dart) checks two transfers and retry after a failed save. Check the warning, overrides and long smudge sessions under memory pressure on S25 and iPad.

**[Editable strokes → progress and next task](EDITABLE_STROKES.md)** · M4 now supports a rolling session of recent strokes. On the S25, use Canvas actions → Edit strokes, identify an earlier stroke with the eye control, and check overlap, editing latency, evictions and memory pressure. Keep session data out of project files.

**Gallery selection · Implemented.** Hold and release a drawing to begin selection. Duplicate and Trash share the toolbar with Select All and Export when space permits. [Gallery grid tests](../test/gallery_grid_test.dart) cover cancellation, returning after a drag, slight finger movement, stacking, reordering and both toolbar layouts. Check long presses near a scroll edge and large system text on device.

**Gallery previews · Automatic refresh implemented.** The thumbnail marker records the saved artwork revision, page palette and PNG checksum. Cache misses rebuild one drawing at a time from the saved artwork. Verify a cold start with a large gallery, a rotated drawing after autosave, small stack cards and linked page colors on device. [Regression tests](../test/gallery_refresh_test.dart) cover an open gallery, unchanged timestamps, palette edits, missing files and corrupted PNGs.

**Pencil and edge drawing · Device verification pending.** Start on the desk, shade across a rotated corner, leave and return. Check a short tap still dismisses controls and one Undo removes all crossings. Pencil now rejects one- and two-sample tilt spikes. On the S Pen check rapid changes around the calibrated angle and the two-sample delay when starting sideways. The temporary desk guide follows the rendered nib footprint. [Edge tests](../test/desk_stroke_test.dart) compare Ink widths across both edges at 33% on rotated paper with changing pressure. The touch regression compares desk pixels before and after a stabilized stroke ends outside the paper. Vellum, both Airbrushes and Jetpack Soft now have coverage checks across the edge. Verify thumb lift and profile long soft strokes on the phone. A thin blue processing trail shows queued input during slow strokes. Verify catch-up and lift latency on large layered paintings.

**Hold Undo · Implemented.** Verify tap, sustained hold, release, cancellation and stopping at empty history with a pen and finger. Check Redo and the branch picker after several repeated undos. Taps are instant. Holding visually retracts eligible recent strokes over 145 ms at the existing 180 ms cadence. Check tight loops, scattered marks, pen-up, interruption and reduced motion on release hardware.

**Fill corners and speed · Device verification pending.** Stock Ink tests cover 16 tapered shapes and gap settings, including a 10-pixel blank run at the default gap. On S25, repeat the pointed zigzag on a transparent layer at Off and 1 px, then inspect the tips at high zoom. Check a contrasting fill, thin dividers, and undo during a slow reveal. Settings runs from 0.01× to instant 1× with 0.5× as default. Check the eased handoff from the bloom at 60 and 120 Hz.

**Bucket and ColorDrop · Faster preparation.** The shared editor now processes uniform runs of 32 pixels together and checks 1 px gaps directly. A small drop grows into the reveal without showing the scan order. In a Linux debug comparison with `c545aa42` on 1024 × 768 paper with a vertical soft-edged line at x = 828, the median of five timed editable fills after one warm-up fell from 271 to 29 ms at the default gap. Gaps off went from 179 to 15 ms and 3 px went from 287 to 35 ms. This measures preparation through commit, excluding display. 100 additional comparisons across 50 randomized drawings matched pixel for pixel. Next, measure tap to first visible color on the S25 with narrow enclosures, heavily textured pages and quick drops. Consider progressive exact region discovery if the longest waits remain noticeable.

**[Branching undo](FLUTTER_LAB.md#undo-endings) · Implemented, device check pending.** Undo twice, draw a different ending, then hold the marked Redo arrow and switch between paths. Up to six inactive paths share the page’s existing history budget. [Tests](../test/undo_branches_test.dart) cover forks, page navigation tokens, layer and frame changes, queued saves, eviction and pressure. On the S25 check peak and retained RAM, repeated switching, process recording, and latency at the first pen lift after Undo.

In three alternating Linux debug comparisons with `c35f8458`, each version drew 3,600 measured 12 px Direct round strokes per run on 256 × 256 paper with editable stroke capture. Each batch drew 180 short strokes after six forks. Baseline p95 times were 2.58, 2.67 and 2.38 ms. With six alternatives they were 2.84, 2.80 and 2.27 ms. This times complete strokes including pen lift. Compare frame timing and GC on release hardware before claiming parity.

**[Tip controls](FLUTTER_LAB.md#tools-and-transform) · Implemented.** Verify the transient tip name, unobstructed imprint and numeric readout with a physical stylus. Check saved size and opacity stops on both dock orientations, across tip switches and after restart. Validate the snap radius for fine adjustments.

**Brush performance watchlist · S25 Stress v2.2 before soft-dab changes.** At 96 px, Tilt shader, Jetpack Soft, Jetpack Stamp, Aurora, Dry Rake and Split Reed each timed out on at least one path. Vellum reached 26.26 ms on the sweep. At 512 px and up, watch Airbrush, Hard airbrush, both built-in graphite tips, Pencil, Jetpack Graphite and the glass effects. Bubbles and Liquid Glass can time out during warm-up before a measured frame. Some oversized scattered tips leave no mark. Treat that as a coverage question, never a speed win. [Local soft-dab tests](PERFORMANCE.md#soft-brush-sweeps-over-alternating-colors) cover four tips. Next, rerun on S25 with the same settings. If Jetpack Soft still misses budget, compare its overlapping particles with a batched rendering prototype before changing brush appearance or retiring a preset.

**[Brush stress tests](BRUSH_ENGINE.md#brush-stress-tests)** · S25 Android release Stress v2.2 reported 13 timeouts for Tilt shader, 12 for Sketch pencil and two for Pencil. At 96 px the Tilt shader side sweep timed out after 25 of 48 frames. Sketch pencil took 13.44 ms and Pencil took 13.70 ms on that path. The built-in graphite tips now reuse exact mixed-color blends. Repeat the same test and check actual pen latency on shaded artwork. Next, profile Jetpack Soft at 96 px, Airbrush and Pencil at 512 px and oversized glass marks. Check GPU load and sustained temperature separately.

On Linux in Flutter debug, a short Pencil comparison against `9f917812` used 26 moves of (30, 4) px at pressure 0.46, tilt 1.1 rad and bearing 0.3 rad on a fresh 1024 × 768 page. Median time per move fell from 11.14 to 1.86 ms at 96 px and 11.81 to 5.28 ms at 512 px. The 96 px p95 rose from 15.46 to 27.69 ms in this short run. Repeat on release hardware. In a separate local Stress v2.2 run the 96 px curve and 512 px side path exceeded 750 ms. The 96 px side p95 was 23.48 ms. Check sustained light-pressure shading, varying pressure over previous colors, time spent in a single large dab and latency on lift.

The Linux debug v2.1 run covered 52 factory brushes, 303 sizes across those brushes and 606 paths. 154 paths on 30 tips exceeded 750 ms. Another 39 paths produced no mark. All six Manga presets, Chisel and Pixel Line completed at every tested size. In an alternating comparison with `1b187dd9`, the 512 px Chisel sweep fell from 22.24 to 1.81 ms p95 and the 96 px Manga dots 50% sweep fell from 24.90 to 5.91 ms. Jetpack Soft at 96 px still needed about 150 ms in that uncapped sweep. These are local debug comparisons only.

**[Character creator and music video](CHARACTER_CREATOR.md)** · C1 layer workflow available in Canvas actions. Verify face and outfit swaps on the S25 after posing a copy. Next add editable pivots and linked source art. Prove audio sync and MP4 export for a recorded shot. Keep game sprites and live avatars as explicit targets.

**Migration status, 14 December 2026.** Android and iOS now launch the Flutter gallery directly. The upgrade migrates native drawings automatically. An Android API 35 in-place debug upgrade of a drawing created with the Kotlin editor preserved every painted pixel and the replay bytes. A cold restart showed one copy. The signed Android dev update was published. The iPhone simulator upgrade and cross-platform artwork checks passed. TestFlight processed build 86 for internal testers. The iPad UI check captured its blank reference before the paper appeared. Its screenshot check now waits for rendered paper.

**[Flutter root migration](NATIVE_RETIREMENT.md), 16 December 2026.** Run `flutter run` from the repository root with Flutter 3.50.1. The original editor is under `legacy/`. All 364 Kotlin tests passed after relocation. An isolated Android debug build with the host, media plugin and a minimal Dart entry point passed lint and APK checks. The local SDK has Dart 3.11.5 and Linux lacks libportal headers. [Android dev build](https://github.com/khonager/TipStroke/actions/runs/49808272751) from `e6c3cab1` installed in place on the S25 as `0.1.3-dev.219591083`. The [iPad simulator](https://github.com/khonager/TipStroke/actions/runs/49808272689/job/153458177616) passed draw/reopen, vault, PNG, GIF and editable export checks, then failed the saved project count. Check the reported paths on the next run. Both gallery projects must contain ink. Verify the pinned local shell, iOS damaged-progress staging and full-resolution export after upgrades.

The native Linux runner opens the shared Flutter gallery. Desktop checks cover drawing persistence, tablet shortcut binding and MP4 encoding/decoding. Input from a physical XP-Pen remains to be verified. [Linux setup](LINUX.md)


## Shared canvas and personal brush order

SVG uses the regular drawing surface, camera, header and dock. Check pen input, two-finger navigation and the file picker on mobile. Mixed raster and vector layers remain open. The drawing chooser supports sorting nibs among presets and hiding tips locally. Verify that restored tips keep their pins. Laser trails now use a single fill per gesture. Check fades during fast turns on the S25. Jetpack Soft measured 9.55 ms at 96 px on that phone and remains the only factory tip above the smooth CPU budget in that run.

## Mobile CI follow-up

On `628cdfef`, Maven Central rate-limited the Kotlin 2.4.20 plugin marker, the Android emulator timed out starting the attachment receiver and the iPhone disk check found ink in only one project. Use the mirror during Flutter settings evaluation, wait for Android boot broadcasts before cold launch, and wait for the gallery before terminating the iPhone app after editing the native copy. Keep both saved-ink assertions and the renamed attachment check.

## Vector drawings and glass brushes

[Vector drawings](FLUTTER_LAB.md#vector-drawings) support editable paths, SVG and PNG export, and pose animation. Check file pickers, save and reopen, and stylus editing on both mobile hosts. Bubbles paints a round soap film that stretches under the pen. Liquid Glass sweeps an open ribbon. Both stay in Experimental pending [default brush checks](BRUSH_ENGINE.md#release-checks-for-a-default-brush), including sharp bends and sustained pressure changes.

## Replace color, 14 December

Tools → Replace color now uses the canvas camera, a compact replacement bar and the shared live color picker. It edits existing paint across a frame range in one undo step. Nearby shades preserve RGB differences by default. Tap the active picker mode again to copy the color, or use the copy button beside Hex. The [animation notes](FLUTTER_PARITY.md#replace-color) describe matching and selection scope. Check stylus lasso accuracy and playback speed on physical phones with long timelines.

## Release checks, 14 December

The iPhone GIF share test failed when XCTest queried an offscreen Copy action. It now waits for either share sheet container and uses visible coordinates or dismissal gestures. Both simulators and all eight workflows passed on `630bad19`. The Android editor comparison workflow was retired with the native editor. Keep the native project round trip for existing drawings.

## Canvas tools and pinned tips, 14 December

Hand and Laser pointer are in Tools. Gallery options and Canvas actions include the [icon legend](ICON_DESIGNS.md), local drafts, PNG and ZIP sharing and release contenders. Verify the Files and share sheets on both mobile hosts. Reordering in Pinned updates the dock on each drop. Verify stylus contact, palm rejection and dragging pins on a phone and tablet.

## Mobile release verification, 14 December

Android dev 0.1.3-dev.219392980 and TestFlight 124.2 shipped the Tools shortcut and in-place Transform. All eight workflows passed. Direct Select drags now share the Transform preview. Smudge and Color push previews now sample existing ink. Partial eraser opacity is capped per contact. Return after an empty erase also covers margin taps and blank finger taps in navigation mode. Verify large layered selections, repeated pickups, placement, undo and tablet pressure against the full-pressure previews on hardware.

## Rounded screens, 14 December

The editor now fits the outside corners of its controls to reported display curves. Gallery and panel spacing account for the same geometry. Layout tests cover asymmetric radii, all four rotations, punch holes, safe areas and floating cutouts. Verify the physical edge gap on a Galaxy S25 and an iPhone with Dynamic Island. Screenshots alone omit the hardware mask.

## Gallery and project handoff, 14 December

Stack covers follow the front drawing’s proportions. Rear sheets lag behind fast scrolling, with more motion for taller stacks. The gallery remembers pinch size separately for each stack and Trash. A folder change publishes the new cards and zoom together after loading. Trash uses the same gradual thumbnail sizing as the main gallery. Tap a compact thumbnail to reveal Restore when captions are hidden. Trash supports confirmed bulk deletion and a 30-day recovery window. Successful shares record only the reported app or action. Android opens project attachments without depending on provider display names. The gallery transfer test exports two layers, imports a renamed copy into an empty gallery and saves another layer. Android CI also sends that export through a content URI on API 35. Check real chat attachment permissions on hardware.

## Editor controls and touch selection

On device, check horizontal range selection and cancellation, pulling a fitted preview back to its card, and carrying drawings over the stack back arrow. Check clip handles and decoder latency on long movies, then export a drawing-only lead-in, footage and a hand-drawn ending.

Verify file drags from Files and Photos into Drawings and an open canvas on both mobile hosts and from a Linux file manager. Check PNG and editable drag-out to other apps, including cancellation, slow providers and unsupported targets. Compare native edit dates after upgrade, category headers, reverse sort and reduced-motion stack entry.

Verify gallery pinch across cards versus spreading on one drawing, and stable scroll position entering Select and Reorder.

Verify 100 px eraser strokes on paint and image layers, including pressure changes, undo and reopen. Check cancellation and confirmation in the gallery, pinned tips, categories, pages, layers and media tracks, including reduced motion.

Check the Recent and Average slot counts independently on a tablet and turn the device with Select open. Check both compact rows with large text, Modify inside an existing selection, and dragging a completed polygon while the panel is hidden. On both mobile hosts, compare a two-finger camera gesture with adding a second finger during a selection drag. Verify continued movement with either finger, then placement and undo.

## 0.1.2 release verification

The compact tip dock exposed its brush samples as images on iPhone and iPad. The active tip now exposes the Brushes button and its name. Tap selects a tip and tapping the selected tip opens its replacement picker. Holding a tip or Eraser shows sliders in a single row along the bottom or a single column on the side. Check that the open controls follow tip changes, including library replacements and eraser switches, and that the selected control shows the new value. Shared widget tests cover button semantics, tap and hold behavior, and placement across phone and tablet layouts. The release checks include drawing and reopening on both simulators, TestFlight processing, the signed Android APK and both Pantheon channels.

## Brush performance

The [on-device brush test](BRUSH_LIBRARY.md#brush-performance-in-the-shared-editor)
covers individual tips, filtered collections and factory defaults. On Android
and iOS release builds, copy the default report and compare warnings with
stylus feedback at the tested sizes. Check the same imported tip before and
after reducing its size.

The motion and dock tests now wait for pending sketch, recording and
preference writes before removing their temporary drawings. The native
import check uses the same pinned Maven mirror as the release build.

## Opening shared projects

Android View and Share and iOS document opening now feed the gallery importer. Verify tapping a real WhatsApp attachment on Android and opening from Files on iOS, both from a cold start and during editing. Android built successfully, but the connected phone rejected the debug update for insufficient storage.

## Multi-page editor

Multi-page projects support horizontal and vertical page turns, a thumbnail gallery, linked project colors, and editable exchange. The page navigator shares the editor toolbar surface. The shared tests cover a 10,000-page index jump, editing across page turns, and project exchange. Physical iPad page-turn performance remains open.

## Page orientation

The shared editor keeps each page’s nearest quarter-turn through Fit, reopening, drawing progress and animation export. Regression tests cover rotated edges, unchanged tile files and pixel placement in portrait exports. On Android and iOS, verify a 16:9 sheet turned to 9:16 beside an unchanged landscape page, then check replay and an exported movie on the device.

Device turns leave the gallery, paper and toolbar slots fixed while turning the controls in place. The shared regression checks button positions, zoom, pan, angle and stylus input across device turns. Verify on a phone and tablet by turning through both landscapes with a zoomed drawing, opening Colors and Layers, then returning to the gallery while still sideways.

## Imported media timing

The drawing timeline and clip preview use Loop, Once and Ping-pong for imported media. Animation timing offers source FPS matching. Verify a short GIF and video on both hosts, including the loop boundary and reverse playback of the video.

## Tablet comparison, 10 December

| Priority | Observed difference | Change to check |
| --- | --- | --- |
| 1. Tip switching | Kotlin shows recognizable pinned stroke samples and opens a compact tip chooser. Flutter shows generic pin icons and opens the full management shelf to replace a pin. | Put samples beside the canvas and give pinned slots a quick searchable chooser with a path to the full library. Preserve custom tips, categories, library editing and drag ordering. |
| 2. Canvas controls | On the landscape Xiaomi Pad 6 the Flutter favorites and colors sit below the drawing. Kotlin keeps tips at the left and colors near Layers. | Use the available tablet width. Check narrow windows, large text and access to every tool. |
| 3. Gallery | Reorder, import, preview size and selection take an extra menu visit in the wide Flutter gallery. | The wide header exposes these actions. Preview size opens a live slider from fitting all artwork in the current gallery to a single full-width column. Intermediate sizes redistribute width across columns and reflow drawings. Shared tests cover both limits, 101 slider positions in both reading directions and reopening at the chosen size. |
| 4. Pen feedback | Flutter repaints artwork to move the hover outline and processes successive Smudge moves before the next display frame. | Isolate cursor painting and check release, cancellation and undo when combining Smudge moves. |
| 5. Large ink strokes | A 1032 px round brush on the installed Flutter build leaves visible gaps between displayed frames. | Measure the same diameter and path, and verify exact saved pixels after optimizing the rasterizer. |
| 6. Large-tip hover | On the tablet the tip-size indicator is normal at 515 px, fades at 516 px and disappears at 517 px. | Check these three adjacent sizes and a tip wider than the visible paper. Keep the true diameter and a visible pen location. |
| 7. Chooser placement | The first tablet build opens the quick chooser in a full-width bottom sheet. The Kotlin chooser is centered and capped at 640 dp. | Center the tablet chooser, leave the canvas visible around it, and give the full library room for its larger cards. |

The local `flutter-tablet-parity` build is installed alongside the existing app on the Xiaomi Pad 6 as **TipStroke Parity**. Device checks covered the centered chooser, access to the full library, reopening the test drawing, and the 515–517 px hover rim. The shared suite passed 516 tests, and the fixture-dependent native edit and replay checks passed separately. The [large brush measurements](PERFORMANCE.md#wide-jetpack-round-on-a-2816-px-square) compare both Flutter builds. A matched Kotlin pen-latency measurement and physical Apple Pencil testing are still open.

## Pad 6 comparison follow-up

1. Reopen the quick chooser after searching and switching sections. Kotlin retains the drawing and eraser positions separately. Flutter currently creates fresh search and scroll controllers each time. Preserve the active search, section and grid position during the drawing session.
2. Compare five brush marks and the visible advance of ordinary and wide round strokes in both editors on a 2816 px square at 63% zoom. Record physical pen feel separately from injected events.
3. The 32 px Hard airbrush ramp darkened toward solid ink in Flutter while Kotlin retained the preset’s translucent stroke. Check within-stroke overlap against opacity and verify that a second stroke still builds color.
4. On blank paper, the 1032 px Flutter round brush delivered only 2–3 distinct advances of the stroke edge during the injected sweep. Kotlin showed 37–41. Test whether skipping the already-solid overlap between neighboring dabs restores interactive feedback.

The chooser restoration, airbrush opacity fix and wide-round overlap optimization are on the development branch. At 1032 px, Flutter now shows 53–59 advances against Kotlin’s 37–41 across three captures. The Android JVM suite passed. All 518 enabled Flutter tests passed, and the fixture-dependent native interchange tests passed separately. The S25 passed portrait save/reopen and landscape drawing on a second layer. [Matched captures and timings](PERFORMANCE.md#matched-pad-6-strokes-on-blank-paper-10-december-2026)

5. Compare the library Pencil’s broad tilted marks. The Flutter ramp becomes much darker than the native graphite at high tilt. The stock library Pencil now preserves translucent grain where dabs overlap within one stroke. A retrace and Undo regression checks that layering a separate stroke still deepens the mark. Pixel comparisons also cover the matching Pencil and airbrush erasers on raster layers and photo masks. Physical pen feedback remains open.

6. The native quick chooser has an actions menu on each tip. Flutter still requires opening the full library to favorite a tip, move its pin or edit its groups. The quick chooser now handles favorites, pin order, group membership and custom tip names. Selecting a tip still takes one tap.

The physical Pad 6 check found occasional trailing ink, stock Ink lag near 1000 px and a flickering hover outline near 2000 px. Compare stock Ink separately from Jetpack Round and check a moving large hover rim. A physical iPad is unavailable. The shared iOS host already routes system Pencil tap and squeeze actions. Use only gestures the hardware reports. On the Pad 6 the revised stock Ink showed 56 advances at full pressure and 42 at 70% pressure. The 2000 px moving rim retained stronger contrast on both sides. The tester repeated the slow hover and fast Ink stroke with the physical pen and accepted both. The S25 exported a readable 2048 × 2048 PNG to Gallery and returned from 83% zoom to its 50% fit with a fast inward pinch. The local Android JVM tests and Android lint passed.

7. A new Kotlin library opens the chooser on three starter favorites. With no saved favorites Flutter opened the larger Pinned section. Fresh libraries now start with Pencil, Ink and Airbrush. Explicitly empty native or shared favorites stay empty.

## Canvas space follow-up

1. Remove the permanent tip-group strip. Keep brush groups, nibs and tuning available on demand.
2. Stack size above opacity on one narrow edge rail in portrait and landscape, including the compact adjustment view.
3. Dock Layers at the screen edge and keep the live canvas visible during changes. Verify phone, tablet and large-text layouts.

The shared editor restores one-tap group shortcuts beside pinned brushes. Brushes opens the searchable chooser directly on phones and tablets. Tapping the active Eraser opens its tip choices. Tools owns the drawing tools tray. Size sits above opacity in a single collapsible 56 dp rail. Layers opens against the right edge. Dragging a paint row previews the new stacking order on the paper before release, and canceling restores the original order. Color picking leaves the paper at its actual brightness; live raster adjustments and tablet selection controls sit at the edge.

The updated Android build was installed alongside the original app on the Pad 6. The two slider tracks shared the same horizontal center at device x = 2800 on the 2880 px display. Opening the library from Pen exposed the Manga and Jetpack Ink groups. The layer drag tests compare visible pixels while holding a row. Layout tests cover portrait, both landscape orientations and 200% text. [Pad 6 drawing controls](performance/pad6/edge-controls.png) · [Pad 6 Layers panel](performance/pad6/edge-layers.png)

## Precision controls and linked animation colors

The edge tracks show their labels and values during hover or contact. Horizontal distance controls vertical drag sensitivity. The Pad 6 check moved the size from 89 to 90 px with one fine drag. The shared widget tests also check one percentage-point opacity changes and stylus hover on both rail layouts.

Development now lives on `unstable`. The shared canvas has translucent control surfaces, accepts picker changes on outside tap, and applies linked colors during texture upload or compositing. Physical stylus latency on linked layers still needs a matched device measurement.

Shared drawing progress continues through canvas resizing. Replay and export fit earlier steps into the latest recorded canvas.

Colors can create a **New linked color layer** with a name such as Face or Jacket. Layers shows a swatch next to each named layer, and Colors identifies the current recolor target. Changing its color updates the artwork across the whole animation in one undo step. The Pad 6 check drew on two cels, reopened the drawing and changed its color through the picker. Automated checks compare translucent ink and independent paint after save/reopen, Undo/Redo and native package export. [Input](INPUT.md#painting-with-a-linked-color) · [Storage](PROJECT_FORMAT.md#linked-animation-colors)

## What you can install

- **Android via Core · .45 published.** Choose TipStroke → Development → Other versions → 0.1.0-flutter.45. Slider previews render the current brush size, so resizing Manga dots changes the painted area while the dots keep their spacing. The signed release passed the Android upgrade checks and all four editor comparisons. Core displayed .45 in its version picker. [Signed APK](https://github.com/khonager/TipStroke/releases/tag/flutter-lab-45) · [Release checks](https://github.com/khonager/TipStroke/actions/runs/48878784381) · [Core install check](https://github.com/khonager/TipStroke/actions/runs/48884607407)
- **iPhone and iPad via TestFlight · .44 verified.** Install TipStroke **0.1.1 (81)**. App Store Connect confirmed the build is in beta testing and linked to all three existing internal groups. The iPhone and iPad simulators both passed the drawing and vault workflows. [TestFlight confirmation](https://github.com/khonager/TipStroke/actions/runs/47204785517) · [Device checks](https://github.com/khonager/TipStroke/actions/runs/47204727088)

## In progress

| Work | Current status |
| --- | --- |
| Next bundle | Bucket Fill and the eyedropper stay legible on white paper. A failed video seek clears the old frame and its sampled colors. Moving photos reuse decoded sources during export. Gallery drops preview their destination, onion controls avoid redundant redraws, and paged exports discard tile lookup entries from earlier cels. The shared suite passed 513 tests. A separate check passed the Android → Flutter → Android editable round trip and replayed the result in Flutter. [Development review](https://github.com/khonager/TipStroke/pull/6) · [Native file exchange](https://github.com/khonager/TipStroke/actions/runs/47217554624) |
| Animation parity | Reopened split PNGs and videos respect paint layer order and onion skins. Export omits the ghosts. Android and iPhone also exported a moving video over a second video with 24 changing paint cels and verified three positions from the MP4. A 48-cel 1024 px raster animation on the physical Pad 6 displayed 23.96 updates/s at a 24 fps target. Sustained multilayer video playback remains open. [Measurements](PERFORMANCE.md#changing-paint-over-two-video-layers) [Animation checklist](FLUTTER_PARITY.md#animation-and-the-native-editor-cutover) |

## Next milestones

1. **Finish the native workflow comparisons.** Check remaining gesture, layer, selection and file-exchange cases against the original editor. [Feature checklist](FLUTTER_PARITY.md#checks-for-each-workflow)
2. **Check pen feel on hardware.** Confirm tilt, pressure, palm rejection and perceived input latency on physical devices. S25 frame pacing also needs a hardware measurement.
3. **Retire the original editor.** Promote the shared editor after the remaining comparisons, hardware checks and migration of existing artwork are verified. Preserve the readers needed for original files and recordings.

<details>
<summary>Recent release and regression checks</summary>

- **.44 Android verification complete.** The release branch contains the full-screen canvas, progress export speed and floating preview changes. Its shared Flutter source passed 507 tests. The Android writer re-export check ran separately before the toolbar change. The final layer change also passed 40 focused tests. Drag a timed photo or video to the upper or lower half of a paint row to place it on either side, including behind the bottom layer. A drop indicator marks the destination and Undo restores its previous position. The signed Android build passed comparisons at 1K, 2K, 4K and 8K. [Core install](https://github.com/khonager/TipStroke/actions/runs/47204199148) · [Signed Android build](https://github.com/khonager/TipStroke/actions/runs/47204200498) [Release candidate](https://github.com/khonager/TipStroke/tree/release/flutter44-floating-controls) · [Native file exchange](https://github.com/khonager/TipStroke/actions/runs/47204200343)
- The shared drawing surface now extends under the top and bottom tools, side rails and system insets. Empty toolbar space passes touches through to the artwork. A rendered-pixel test paints through both toolbar rows while layout checks cover phone and tablet sizes, landscape and large text.
- Drawing-progress export on the development branch offers 0.25×, 0.5×, 1×, 2× and 4× in the editor and gallery for GIF, MP4 and PNG sequences. The editor previews the duration. Exported GIF timing and PNG sequence timing passed in the full 505-test run, with one fixture-dependent check skipped locally. Android and iPhone encoded and decoded the slowest and fastest MP4s, verified their timing and sampled the rendered artwork. Both platforms also saved and reopened the same brush pixels. [Mobile MP4 timing](https://github.com/khonager/TipStroke/actions/runs/47204343131)
- Tablet layout tests cover Replace color and its expanded settings, the tip dock, header and centered Android caption across all four turns in portrait and landscape windows. The previous layout reproduced a 4 dp overlap and a 24 dp unused strip in the 1152 × 720 fixture.
- A longer pull grows the flat, canvas-colored tab into the cached preview. Holding over trash fills the circle with artwork and tilts the lid. Only release dismisses the overlay. Widget tests check continuity on both edges, the circular target, dragging away and pointer cancellation. Xiaomi Pad 6 still intercepts swipes from the outermost pixels, but Android Back now keeps the drawing open. Use the editor arrow to leave.
- The floating canvas preview now reuses a moving photo across frames, including photos between paint layers. It releases its two cached source images when tucked, replaced or warned about memory. A test checks displayed pixels and file reads across a pose change and memory warning.
- After splitting an animated image or video, either half can be extended to reveal the original motion keys again. A save/reopen regression checks both halves at and between keyframes. As in the original editor, each half retains its keys and they count toward the project keyframe limit.


After the .40 cutoff, the frame strip keeps the scrubbed thumbnail visible in long animations. Releasing inside a held drawing preserves the exact tick for playback. Shared tests scrub between frames 1 and 50 and resume from inside an eight-tick hold. Onion skins now follow each neighboring drawing’s clipping mask. Recorded image motion preserves flips, stretches and mesh changes. A 300-cel held pose reuses its painted tiles and keeps the edit preceding the recording available to undo. Stroke reveals respect layer locks and preserve each cel’s protected transparency. The .41 candidate passed 486 shared tests with one Android-writer check skipped locally. Larger moving-photo recordings compress inactive cels after 16 MiB of finished raw tiles. The regression checks saving, reopening, pixels, undo and redo. [Animation changes](https://github.com/khonager/TipStroke/compare/79293a8...3b6e22f)

After the .41 cutoff, pausing playback brings the selected drawing into view in the frame strip, including when playback has moved many frames past the last visible thumbnail. A regression test pauses on frame 49 of 50. The expanded video timeline has previous and next drawing-step buttons for exact placement. Scrubbing in either direction brings the active drawing thumbnail into view. The expanded readout shows the playhead time and total duration. In the clip editor, touching the scrubber pauses playback at the chosen time. Tapping the playing preview also pauses it. An unchanged still-photo pose reuses the displayed preview while scrubbing. The full shared suite passed 493 tests with the Android writer fixture. The separate Android re-export check runs in the file-exchange workflow. Next undrawn advances a full drawing tick at 12, 24 and 30 fps. Adjacent new 24 fps video drawings cover the full second, including the fractional frame boundaries. Native animation import now indexes occupied cel directories. Opening a 3,000-frame, eight-layer fixture with two painted cels took 135 ms in the cloud comparison, down from 2.48 s.

After the .41 cutoff, importing an older animation preserves an uncropped photo frame alongside a warped or cropped one. Repeated photo poses reuse the rendered pixels, and editing one frame keeps its neighbor intact. A fresh Android-written project passed the complete Flutter edit, Android reopen and Flutter replay check on this branch. [File exchange check](https://github.com/khonager/TipStroke/actions/runs/47172200925) · [Import fix](https://github.com/khonager/TipStroke/commit/c6b34c5)

After the .42 cutoff, importing a native animation keeps up to 16 MiB of inactive raster paint and rendered photo poses expanded across the import. Additional inactive cels are compressed. Consecutive held photo poses share the compressed tiles, and editing one preserves the other. A 68-frame painted fixture preserved the selected drawing and the final drawing after save and reopen. Undo after deleting a video drawing returns to the precise time within its hold. Redo moves back to the neighboring drawing. A recovered clip preview also clears the previous decoder message. The full development suite passed 497 tests with one Android re-export check skipped locally. A subsequent timeline regression covers resuming a video in its final millisecond and replaying from the beginning once it finishes. The clip editor now restarts on the first frame immediately and schedules playback previews against the display clock. All 32 clip and coverage tests passed. Physical playback smoothness remains to be measured. Long clips now build only the visible transform-key buttons as you scroll. A test opens the last visible key in a trimmed 102-key clip at its exact time. Moving a PNG in the clip editor or the drawing canvas now reuses its decoded source. Tests check the changed canvas pixels and the source reload after a memory warning. Rapid scrubbing now keeps one compressed frame loading and replaces the pending frame as the finger moves. Tests check that superseded frames never start decoding and that releasing shows and saves the chosen drawing. An 8K layer test also verified immediate thumbnail reuse on reopening. The scrubber now gives both frames of a two-frame animation a reachable touch area. While a saved drawing loads, the playhead stays at the selected time and a pen touch leaves the previous drawing intact. The full shared suite passed 502 tests. The one locally skipped Android re-export check passed in the [Android file exchange](https://github.com/khonager/TipStroke/actions/runs/47180397046).

After the .44 cutoff, motion exports from the editor and gallery reuse decoded photos as their position changes. The export can retain up to two source images totaling at most 16 MiB. A regression checks the exported pixels and counts image reads for placement above and below paint. The full shared suite passed 508 tests, with the separate Android writer check skipped locally.

</details>

<details>
<summary>Verification and changes in testing</summary>

- **Animation scrubbing and tap to pause · .40 available in Core.** Drag the scrubber below the frame thumbnails to move backward or forward, including across held frames. Tap the canvas during playback to pause and draw on that frame with your next stroke. Two fingers still pan and zoom during playback. The .40 shared suite passed 481 tests. The separate Android writer exchange check also passed. Both mobile codec checks passed. The comparison job downloaded the first Android attempt, whose screenshot had been covered by Pixel Launcher. A direct comparison of the two successful job artifacts matched all 425,984 bytes of reopened artwork. [Codec checks](https://github.com/khonager/TipStroke/actions/runs/47160807544). [Android build](https://github.com/khonager/TipStroke/actions/runs/47160807239) · [Core picker](https://github.com/khonager/TipStroke/actions/runs/47160805558) · [iPhone and iPad](https://github.com/khonager/TipStroke/actions/runs/47166700661) · [Native exchange](https://github.com/khonager/TipStroke/actions/runs/47160807246). [Implementation and tests](https://github.com/khonager/TipStroke/commit/e836bcc)
- **.39 release verified on Android.** The signed Android upgrade passed on the emulator, including entering the vault with an app passcode, posting and cancelling the system recovery notification, and unlocking again with the original code. Both mobile hosts passed the codec round trip and matched the reopened artwork. All four canvas comparisons passed, including the 1K four-layer retry. The signed .39 APK is published. [Release](https://github.com/khonager/TipStroke/releases/tag/flutter-lab-39). [Android release checks](https://github.com/khonager/TipStroke/actions/runs/47152353858) · [Cross-platform artwork](https://github.com/khonager/TipStroke/actions/runs/47152353517) · [Core upgrade](https://github.com/khonager/TipStroke/actions/runs/47152391777)
- .38 passed 469 shared tests, the native exchange test, all four Android canvas comparisons and the Core installation check. [Android](https://github.com/khonager/TipStroke/actions/runs/47137992426) · [Native exchange](https://github.com/khonager/TipStroke/actions/runs/47137992330)
- The gallery vault passed Android system PIN authentication, relocking after Home, and restoring a drawing. The iPhone test timed out waiting for biometric authentication. The .38 retry starts the pull from the gallery scroll area and handles privacy consent from either the app or SpringBoard. Physical Face ID still needs a device. [Android vault](https://github.com/khonager/TipStroke/actions/runs/47107208243) · [Apple vault](https://github.com/khonager/TipStroke/actions/runs/47129835068)
- **Full-HD export verified.** Both mobile hosts exported and verified a 20-minute 1080p held-photo MP4. Android took 38 min 30 s and peaked at 273 MiB of sampled process memory. The iPhone simulator took 9 min 6 s and peaked at 1.18 GiB. [Export trial](https://github.com/khonager/TipStroke/actions/runs/47130302815)
- **Measure long animations.** Six full-resolution seeks through a 20-minute 1080p movie with a moving subject and a separate paint layer passed on both mobile hosts. Each seek took 0.76–1.54 s on the Android emulator and 0.30–0.48 s on the iPhone simulator. Sampled process memory rose by 4.4 MiB and 18.1 MiB respectively. Both hosts also exported and reopened a 20-minute 192 × 108 held-photo animation. The full-HD export trial checks dimensions, duration and the actor’s position after reopening the MP4. Physical-device measurements remain open. [Full-HD export trial](https://github.com/khonager/TipStroke/actions/runs/47130302815) [Mobile results](https://github.com/khonager/TipStroke/actions/runs/47123114810)
- The development gallery shows which original drawing it is copying and lets you stop after that drawing. Opening the picker again offers the remaining originals. Project imports verify file checksums before adding drawings to the gallery. Editable copies also preserve original Android and Apple replay files across reopening and re-export. Flutter now plays and exports original Apple recording steps before new Flutter steps. Apple hosts now prepare retained Android TSR recordings when playback or export is requested. Android hosts now use the historical Android brush renderer for retained TSR steps. Cloud checks cover replay and GIF export. The .37 native Android import and replay pixel check passed. The Android and iPhone codec runs also matched the reopened artwork pixel for pixel. The signed Android upgrade passed, including playing the historical brush recording in the installed app. [Codec comparison](https://github.com/khonager/TipStroke/actions/runs/47127835162) [Native round trip](https://github.com/khonager/TipStroke/actions/runs/47127834854)
- The development vault supports a separate optional app passcode. Its 24-hour reset has a cancel action. Shared tests cover reopening, rejecting an early reset, cancelling during confirmation, and replacing only the app code. The Android and Apple device tests exercise posting and cancelling the system notification. [Android run](https://github.com/khonager/TipStroke/actions/runs/47143521158)
- On the development branch after the .39 cutoff, the timeline previews onion-skin opacity and frame counts while you adjust them. The scrubber gives held drawings their full duration, and neighboring saved frames can release decoded paint after preview. Scrubbing video pauses playback. A playhead and hatching distinguish painted holds from gaps, and single-tick controls adjust a hold without opening settings. Adding the first clip preserves existing drawing exposures, even after changing the video drawing rate. Reopening an older Flutter project that lacks individual source times restores the holds from its saved exposures. The shared suite passed 478 tests with one native-fixture check skipped locally.
- After .38, an empty gallery offers to bring in existing drawings when there are originals left to copy. Opening an older Android drawing directly now keeps the original stack and reopens the same editable copy even if the old manifest lacks a drawing ID. Later stack changes in Flutter are preserved.
- After .38, the vault uses the same staggered covers, preview size and pinch-to-inspect gesture as the gallery. The private preview relocks when the app leaves the foreground. Returning a drawing to the gallery keeps its original proportions.
- After .38, moving a timed photo or video shows the surrounding paint even when a layer uses Multiply. Moving a clip during a crossfade previews the same color mixing as export. Shared tests compare pixels during a drag, check that Cancel keeps the original pose, and count video decoder requests.
- After .37, the brush-library button shows a stroke from the selected pen or custom brush, or the selected pixel pattern. The shared dock now groups drawing tips together at every zoom, including Pencil and the pixel tips. Eraser and Select have dedicated buttons. Smudge and the secondary actions live in Tools. The Pad 6 (USB) and S25 (wireless debugging) both received the same TipStroke Parity APK with the toolbar and resize-recording fixes.
- After .37, editable backups also include drawing steps recorded in Flutter. A round-trip test verifies two replay frames after deleting the source, then appends another step. First-time recovery of a standalone lab sketch also keeps its media, recording and backup generation. A further regression check confirmed that damaged replay imports leave no partial recording.
- The .34 Android build passed four canvas comparisons. The iPad test timed out saving a GIF to Photos. The repeat check watches authorization through export completion. [.34 Android comparisons](https://github.com/khonager/TipStroke/actions/runs/47092881685) · [.34 Apple checks](https://github.com/khonager/TipStroke/actions/runs/47100224796)
- The .35 candidate passed 439 shared tests. Both mobile hosts reopened a 20-minute video, sought across 28,800 frames and checked a moving PNG over the video. Android also passed the 19.17-second seek into an audio tail. [Mobile round trip](https://github.com/khonager/TipStroke/actions/runs/47100630350) · [Long seeks](https://github.com/khonager/TipStroke/actions/runs/47098263060) · [Moving overlay](https://github.com/khonager/TipStroke/actions/runs/47099716031)
- Android saved a movie through Files with matching bytes. Both Apple simulators saved an editable project through Files and the archives passed integrity checks. Editable packages stream to disk. Regression coverage includes importing a movie over 512 MiB and the 2 GiB interchange limit. [Movie export](https://github.com/khonager/TipStroke/actions/runs/47096768352) · [Apple Files export](https://github.com/khonager/TipStroke/actions/runs/47098423563)
- On the development branch, a 20-minute GIF test renders two distinct poses once each and preserves their exact durations on reopening. After .35, held stills reuse rendered pixels during playback and MP4 export. PNG sequences write directly into the ZIP, preserving numbered frames and exposure timing.

</details>

<details>
<summary>Gesture decisions and hardware checks</summary>

Two fingers can navigate during playback. A blocking fill and committing a photo change still block canvas touches. During a stylus rectangle or ellipse drag, a finger constrains the selection. During a pen stroke, touch can modify a held shape or be ignored by palm rejection.

A physical pen reported 73° reliably and 80° at peak. Pressure worked, but its effect looked subtle. The device and brush preset were unspecified. The revised Tilt shader passes pixel-width tests at 0°, 45°, 73° and 80° in both pen bearings. Its feel on hardware, palm rejection and perceived latency still need hands-on confirmation. No device check is currently assigned to you.

</details>

The board changes alongside development when a milestone, release or blocker changes. Its links show live CI results. There is no scheduled Codex task.
