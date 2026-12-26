# Editable strokes

**M4 · Eight-contact diagnostics** · The [phase test](BRUSH_ENGINE.md#eight-stroke-phase-report) records all eight lifts and commits on a disposable paper, comparing Standard and Viewport with the same seed and input. No edit or replay format change. How much of each long gap overlaps image replacement and how much is outside the paint phase? Next compare time-stamped Flutter samples with the separate Android Looper phases.

**M4 · Ordered wet interiors** · [Uniform runs](BRUSH_ENGINE.md#wet-hard-mix-interiors-on-the-ordered-worker) keep point order, one pigment read per pixel and the same pre-stroke tiles in undo. [Crossing tests](../test/ordered_ink_test.dart) replace a saturated texture with a one-hole texture and compare history with serial paint. Next separate worker allocation peaks from recording and UI uploads under pressure. No stroke format change.

**M4 · Hard Mix coverage** · [Deferred visits](BRUSH_ENGINE.md#opaque-hard-mix-visits) use temporary mask state during sliced and ordered painting. Standard remains the eager replay reference. [Tests](../test/mask_path_test.dart) cover brush exchange, hidden coverage, interrupted dabs and history. All 49 host fixtures matched. The 17-contact worker still had 3.87 s of outstanding work after lift. Profile simultaneous recording and worker costs, including slow frame gaps and closure, before changing persistence or considering native sampling. No stored data or default changed.

**M4 · Fixed grain and history** · [Dual checks](../test/ordered_ink_test.dart) compare full-strength mask pairs across both sides of the journal limit, including a nonzero-preserving Hard Mix. The [host runs](BRUSH_ENGINE.md#exact-dual-mask-sampling-and-host-measurements) matched all 96 timed history states and 51 saturated contacts against serial paint. No new cache, replay fields or undo format. How much of the remaining wet cost is secondary reconstruction? Next separate fresh mask samples from repeated eviction work on a long stroke.

**M4 · Exact image stamps** · [Rotated samples](../test/grain_columns_test.dart) compare Add, Screen and glaze with the scalar sampler through forced resumes, overlapping strokes, editing and undo. The contact continues to own the source tile, light buffer and coverage. No new stroke fields. Which texture operations dominate the release build? Next compare a fixed sweep on the shared [image loop](BRUSH_ENGINE.md#exact-image-stamps-and-blending).

**M4 · Ordered Viewport commits** · [Worker tests](../test/ordered_ink_test.dart) compare wet, independent dual, additive, seeded replay, undo and original tile identity. [Sustained input](../test/ink_sustained_test.dart) checks twelve actual editor contacts against every Standard history state. The UI owns the open transaction until a complete version-checked delta arrives. No format change. Can worker raster time and post-lift debt both fall on hardware? Next inspect the eight-contact report alongside the [paired host results](BRUSH_ENGINE.md#ordered-viewport-ink).

**M4 · Sustained pen input** · [Twelve contacts](../test/ink_sustained_test.dart) previously forced eight synchronous commits. All twelve now retain separate history and match serial paint. [Queue tests](../test/ink_queue_test.dart) also check 2103 moves per stroke, deferred Layers, cancellation, suspension, restore and replay. Does the Android main thread stall during a sustained burst with a large project? Next compare the emulator heartbeat with the local slow-call log. The [scratch queue](BRUSH_ENGINE.md#sustained-viewport-input) is transient. No schema change.

**M4 · Resuming exact texture work** · [Forced pauses](../test/grain_columns_test.dart) match scalar sampling for linear light, glaze, wet dual and independent Darken, including editable replay and undo. The temporary grain coordinates hold no brush bytes. [Host timings](BRUSH_ENGINE.md#exact-stamp-throughput) improved for four of six recipes. Why do device engine calls cost more than immediate resumption? Next separate dispatch from texture submission and frame delays on release hardware.

**M4 · Consecutive pen gestures** · [Queue tests](../test/ink_queue_test.dart) preserve contact boundaries, wet pickup order, sample dynamics, cancellation, separate undo, editable replay and persisted pixels. [Navigation](../test/ink_navigation_test.dart) covers a pinch before the first commit and two-finger undo. The new [interaction probe](BRUSH_ENGINE.md#interaction-during-viewport-completion) detected a blocking next contact even after fast initial feedback. Host callbacks improved, total catch-up took longer. Next check maximum queue debt and upload handoff on release devices before moving ordered brush state off the UI isolate.

**M4 · Automated mode comparison** · [Editor checks](../test/ink_device_test.dart) exercise the real menu, private stylus handlers, fixed seeds, interruption, thermal stop, local recovery and unchanged project history. The extended private host run matched all 184 final buffers. No project field changed. Do faster first samples hide a longer wait after lift on release hardware? Next inspect the 65536 px wet dual burst and one installed texture in a single [quick report](BRUSH_ENGINE.md#automated-device-comparison).

**M4 · Row cache** · [Row tests](../test/shape_rows_test.dart) compare dry image paint against Sliced through cancellation, resume, editable replay, undo and redo. Weights are temporary and never enter the brush or document. Does the CPU gain carry over to release hardware? Next time one eligible 1024 px texture through lift and verify the lab reports Row cache used.

**M4 · Viewport preview** · [Editor tests](../test/viewport_editor_test.dart) compare input, seed, cancellation, replay and final layer pixels at two transforms. A bounded worker owns temporary pixels only. The upload transition also covers taps released on either side of the first frame. How visible is the switch from reduced pigment to final paint? Next check a large wet or textured stroke through lift on a tablet.

**M4 · Render scheduling** · [Visible row tests](../test/ink_visible_test.dart), [temporary mask tests](../test/stamp_guide_test.dart) and [editor tests](../test/ink_fidelity_test.dart) cover dry additive traversal, wet and dual fallback, cancellation, a Layers action immediately after lift, replay and reopening. Six modes matched across all 108 host trial buffers. Does drawing the guide before starting raster leave a distracting tail? Next time one fast tablet pen stroke through lift and a layer change.

**M4 · Same-input comparison** · [InkReplay](../lib/ink_replay.dart) borrows the last gesture's pre-stroke tiles, settings and seed only while checking a matching contact, cel, revision and undo token. A private copy per scheduler is compared with the original painted pixels. [Editor tests](../test/ink_fidelity_test.dart) include a deliberately missing mark and additional scratch paint, cancellation, pressure, wet duals and saved additive paint. No new serialized fields. Does hardware deliver different point density under load? Next inspect the gap, pressure, accepted order and pixel counts in one device report.

**M4 · Preview isolation** · [Ink mode tests](../test/ink_mode_test.dart) verify that preview-only pixels stay out of tiles and that overflow, replay, wet duals and cancellation retain ordered results. All 54 measured host buffers matched. Does earlier visible feedback outweigh drain time on low-end devices? Next trace one wet and one textured tip on release hardware.

**M4 · Dry glaze charge** · [Glaze tests](../test/glaze_charge_test.dart) cover shelf migration, exchange, pressure and history. Recorded dynamics remain authoritative for old strokes. Is vendor load active on a dry glaze? Next compare constant-pressure lines with only load changed.

**M4 · Native Paint group** · [Preset tests](../test/paint_presets_test.dart) verify carried pigment after crossing a stripe, tip exchange, editable preview and undo/redo for all four native brushes. The 32 × 32 bristle shape travels inside the tip. No new replay fields are needed. How does pickup feel at light stylus pressure? Next compare the same painted crossing on both mobile hosts.

**M4 · Library preview** · [Isolation tests](../test/brush_preview_test.dart) verify that single stamps, pressure strokes and scale survive exchange without changing paint. All 59 private specimens survived exchange. How close is the relative size curve? Next compare matched picker captures at three preview sizes.

**M4 · Deferred stamp work** · [Queue tests](../test/processing_trail_test.dart) cover sliced wet duals, replacement contacts, pressure, replay and undo. All 27 private rapid gestures matched the earlier final pixels. [Scanline tests](../test/large_stamp_test.dart) now verify an optional intra-dab cursor with replay, undo, cancellation, wet symmetry, dual masks and additive paint. All 30 private measured taps matched the prior renderer. How much time separates the first callback and visible pigment? Next compare default and scanline modes with a device trace including dirty uploads.

**M4 · Wet paint reservoir** · [Wet paint](BRUSH_ENGINE.md#wet-paint-reservoir) records controls in the tip and reconstructs transient load from ordered samples. Tests cover preview, undo, exchange and live stylus. How far should blue travel after a red stroke crosses it? Next compare equal-size PNGs with the same masks and pressure.

**M4 · Field diagnostics** · [Matrix tests](../test/procreate_matrix_test.dart) compare import diagnostics with the decoder, including future values and secondary channels. Of 47 private components, 23 store nonzero size speed and 22 store opacity speed under pressure. Are those filters or velocity gains? Next compare the same pressure ramp at two speeds with a fixed mask before mapping either field.

**M4 · Stamp transforms** · [Shape tests](../test/shape_import_test.dart) cover seeded orientation, direction wrap, secondary transforms, undo and exchange. All 82 prior private ramps retained their pixels. Do signed partial angles and moving grain follow the same phase on iPad? Next compare a marked arrow on a striped grain through a reversal at fixed pressure.

**M4 · Linear light** · [Stamp tests](../test/stamp_blending_test.dart) cover legacy and opt-in exchange, saturated and pale colors, undo, cancel and replay. A private stylus test with both supplied masks crossed green over red and produced #FFEA00. How closely do the fringe and pressure response match on device? Next check matching canvas exports on clear and painted layers. The available photographs establish hue behavior only.

**M4 · Grain coordinates and secondary blocks** · [Editor and sampling tests](../test/image_stamp_test.dart) compare placement, grain filtering and replay. [Tile reuse](../test/mask_path_test.dart) checks gaps after FIFO eviction. Private 41 ramps and 96 large-canvas checkpoints matched the prior renderer. How much time is still spent between input, CPU painting and presentation on mobile? Next follow the [release tracing plan](BRUSH_ENGINE.md#next-performance-gate).

**M4 · Local source libraries** · [Batch import](PROCREATE_BRUSHES.md#resolve-multiple-source-images) matches a second ZIP against both components. In 41 private ramps, 65 candidate files supplied 80 slots, two embedded images took priority and one grain still used an approximation. All 41 matched their own exchange round trips. Are the faint glaze results caused by pressure response or the masks? Next compare a fixed-pressure tap and line at a known diameter in both apps. Verify the large picker flow on Android and iOS. No external masks ship with the app.

**M4 · Textured sweeps** · [Image stamp tests](../test/image_stamp_test.dart) compare six sizes against the general path and exercise editable replay. The private 41 ramps and 72 [stress](BRUSH_ENGINE.md#textured-stamp-performance) snapshots retained identical pixels. How much of the 96 px release sweep still exceeds budget? Next compare the same three saved tips on one Android release, separating timeouts from measured p95.

**M4 · Glaze flow** · [Transfer checks](../test/glaze_flow_test.dart) found the buildup correction for generated sources was lowering capped flow. Removing it on new imports changed nine primary flows and one mask in the 41 ramps. Previous packages retained all pixels. How does opposing pressure response compare on a real pen? Next compare matched samples with original sources before changing transfer curves.

**M4 · Shared sampling** · [Filtering tests](../test/mask_sampling_test.dart) cover power-of-two and irregular repeats across negative seams. The 41 fixed gestures matched every pixel after sharing the fast sampler and skipping transparent single-tip paint. Are tablet stalls during input or at lift? Next compare one dense single and one scattered pair in the same document, recording batch p95 separately from finish time.

**M4 · Secondary sampling** · [Mask tests](../test/mask_path_test.dart) cover smooth interior and border samples. The full private 41-tip ramp stayed pixel-identical. The scattered pair dropped from 92 to 63 ms on the Flutter test host. Does this hold under sustained stylus input? Next check tablet timings on the release build.

**M4 · Stamp intervals and release** · [Seeded path tests](../test/mask_path_test.dart) and [archive controls](../test/procreate_import_test.dart) cover path jitter, speed, pressure, release and editable replay. Pressure drop is opt-in. How much pressure fall do mobile hosts report before lift? Next measure physical releases before considering automatic end taper on wet strokes.

**M4 · Independent mask spacing** · [Path tests](../test/mask_path_test.dart) verify separate intervals, blend, segmentation, legacy pairs and replay. In the private 41-tip comparison, 35 singles stayed pixel-identical and six pairs used independent spacing. Does the bounded history suffice for sparse, scattered impressions? Next profile dense mask sampling on tablet and compare loops using supplied originals.

**M4 · Native Dual brush** · [Tip Studio](BRUSH_LIBRARY.md#dual-brush) creates pairs from two local presets. [Tests](../test/dual_tip_test.dart) cover a rendered sample, replacement, removal, undo, source isolation and exchange. How readable are the controls next to a physical stylus? Next verify the saved pair on both phones and tablets.

**M4 · Transfer and stylus response** · [Paint tests](../test/stamp_transfer_test.dart) cover pressure modulation, startup, active-layer pickup, editable replay and undo. On the private ZIP 41 ramps survived exchange and library reopen. Which transfer curves match the reference at equal diameters? Next compare on S25 and iPad and measure dense three-mask impressions. Roll and pen-up taper remain open.

**M4 · Grain** · [Mask tests](../test/procreate_import_test.dart) cover slip, height, bounds and exchange. The private pair and grain pass changed 33 of 41 ramps from the earlier renderer. Which phase matches the original? Next measure a turn with identical source pixels.

**M4 · Combined stamps** · [Secondary mask tests](../test/procreate_import_test.dart) cover sibling masks, exchange and reset. The private 41-tip ramp changed only the six pairs and reopened pixel-identically. How well does the shared path match independent spacing? Next compare against registered Procreate strokes with the 67 missing mask paths supplied.

**M4 · Stamp color response** · [Color tests](../test/stamp_color_test.dart) exercise per-dab and per-gesture accent variance. The retained gesture stores its stroke color seed for editing. Do pressure and tilt match physical stylus reference ramps? Next compare original and imported taps at known input values.

**M4 · Comparison evidence** · [Runner tests](../test/comparison_runner_test.dart) check deterministic samples, timing boundaries, cancellation and split ZIPs. Do controlled tap widths and buildup match after replacing a generated source? Next compare paired same-size exports and device reports on both hosts.

**Stamp color** · [Buildup and replay](../test/stamp_blending_test.dart) cover active-layer blend, lightness and dab variation. Earlier packages retain Normal and zero variation. Next compare paired exported strokes on dark and white at a known diameter and pressure.

**M4 · Mask sampling** · Shape and grain smoothing are independent stamp options, off for earlier packages. [Coverage tests](../test/mask_sampling_test.dart) measure spray at three pressures and two diameters. Next compare a registered tap with original textures and test device performance.

**M4 · Imported tips** · Lateral and linear jitter replay from independent seed channels with the stroke bearing. Studio can replace matching referenced sources after confirmation. [Tests](../test/procreate_import_test.dart) check directional offsets, pressure and portable masks. Next compare the same gesture using authorized source PNGs.

**Earlier import check** · [Synthetic Procreate tests](../test/procreate_import_test.dart) check deterministic shape and grain pixels after exchange and Reset using the existing stamp engine. A private collection produced 41 distinct strokes with exact TipStroke exchange replay. This earlier check used only the primary component. Does the repeat period match a moving grain on iPad? Next, [compare a reference tap and pressure ramp](PROCREATE_BRUSHES.md#reproducing-comparisons) before changing the renderer.

**M4 · Even paint** · [Coverage tests](../test/even_paint_test.dart) cover pressure, undo, cancellation and editable replay. [Graphite retraces](../test/graphite_overlap_test.dart) at 4, 11, 32, 96 and 256 px matched the first pass after reopening and four more pen lifts. [Intersections](graphite-coverage.png) matched the previous renderer pixel for pixel. [Persistence tests](../test/coverage_persistence_test.dart) cover project exchange, inactive cels, backup recovery and reuse. The remaining question is the cost of large mixed regions. Next, measure peak memory, save time and edit latency on S25 and iPad for a tilted Pencil sweep on clear and prefilled layers with buildup off. Reopen, retrace and compare the grain.

**M4 · Tip Studio** · Stroke snapshots include texture placement and color response. [Replay tests](../test/studio_texture_test.dart) compare pixels across tile boundaries and after portable exchange. Studio settings history is bounded to 75 adjustments and independent of both pad strokes and document history. Next, inspect texture seams on tight reversals and measure latency for a wide, pressure-sensitive stroke with a shared image mask on S25 and iPad. Follow path uses the first movement to orient the opening mark. A tap without movement paints on release.

**M4 · Stroke eraser** · Choose **Tools → Stroke eraser**. A contact uses the original committed tile differences to find touched marks. At opaque same-ink crossings, the saved centerline helps break ties. One sweep previews the surviving strokes in order and commits one undo step. An empty hit leaves pixels alone. A session shares the existing limits across layers and animation frames. Drawing on another frame or inserting frames preserves earlier marks. Duplicated frames begin as raster copies. A timeline background shares its paint across frames.

[Regression tests](../test/stroke_eraser_test.dart) cover crossings, cancellation, pixel tips, frame isolation, the picker and undo. Next, measure pen-up latency on dense overlapping texture strokes on a tablet. Check whether the contact radius feels right at extreme zoom. For longer retention, investigate a bounded disk journal with checkpoints and frozen brush settings. Undo snapshots by themselves lack the input samples required to replay individual strokes.

**M4 · Tip drops** fit one temporary dab or stroke to the measured fill area for a single raster fill edit. Manga screens sample their original grain in document coordinates. Tests compare all six screens with hand-drawn strokes on blank canvases and offset selections wider than the swatch limit. The sample never enters the drawing’s editable stroke list. [Tests](../test/tip_drop_test.dart) cover pencil grain, shared texture buffers, pixel patterns, erasing and undo. The oval and horizontal/vertical strip fixtures check flat and soft tips. Next, check custom image stamps and magnified grain on large tablet canvases.

**M4 live size** · Editable samples and sparse reveal changes retain mid-stroke diameter changes. Last-stroke and timeline tests exercise replay. Xiaomi hardware sizing works in contact. Next, check whether rapid repeated key presses retain the same taper after recoloring on device.

**M4 material check · Fur and Fire.** Both use the shared brush snapshot and deterministic distance-based dabs. [Pixel tests](../test/plume_test.dart) cover exchange, tile crossings, sampling density and undo. [Xiaomi debug review](BRUSH_ENGINE.md#fur-and-fire) covers seven configurations. Next, recolor Fur underneath an unlocked Fire stroke and verify that curls and sparks stay aligned on Apply, Cancel and Undo. Measure long-stroke latency with a physical pen and compare the densest Velvet setting against Fox.

**Material experiment alongside M4** · Experimental Glass uses the existing ribbon stroke and optional finish fields in the brush snapshot. [Tests](../test/brush_configurations_test.dart) verify distinct marks, sharing and persistence. Brush Lab compares isolated render targets only. [Upgrade tests](../test/studio_templates_test.dart) cover removing retired tips while keeping independent copies. Next, check on S25 whether highlights stay anchored through moving, rotating and undoing a recorded Glass stroke, and whether the shader's readback cost leaves room for editable strokes. Keep the existing M4 session budget and canvas renderer until verified.

**Current stage** · M4 rolling session implemented, device validation pending. **Next task** · Measure the number of usable strokes, preview latency, and RAM on the S25 during a long mixed-brush drawing. M3 is deferred to keep project files small.

**M4 stress checks** · [Background tests](../test/brush_background_test.dart) cover keeping a frozen tip separate from live edits. Stress v2.2 still times stroke capture on a private sketch. On S25, check that Undo and Edit strokes target only the drawing during a hidden test. Run timing comparisons separately with the device idle and TipStroke visible.

**M4 input check** · The desk preview now uses the live renderer’s brush footprints. Shape adjustments replace the preview, and editable stroke replay and saved drawings omit it. The renderer captures the Pencil tilt confirmed over three readings and retains the original pressure, speed and bearing for queued samples. Replay uses that recorded tilt directly. Soft airbrush and ink previews use bounded temporary gradient dabs. Edge tests cover undo as one stroke and cancellation. On the S25, draw a tilted Pencil stroke across the edge twice, recolor it in Edit strokes and check that shading and crossings stay aligned. Measure pen-up latency with pending paint.

**M4 graphite verification** · Tilt shader and Sketch pencil now cache mixed pigment blends during a stroke. The recorded gesture format stays unchanged. The [side sweep benchmark](../tool/graphite_benchmark_test.dart) checks final pixels against `cf2521fa` with editable strokes enabled. Next, compare Stress v2.2 on S25, then recolor a tilted stroke over another pigment and check tile boundaries and Undo.

**M4 continuous strokes** · [Pixel tests](../test/continuous_stroke_test.dart) exercise a fast airbrush across tile boundaries and exact replay over existing color after changes in size, tilt, speed and pressure. Round Ink, Airbrush, Hard airbrush and Vellum now sweep consecutive contacts. The [spray benchmark](../tool/spray_benchmark_test.dart) records the new profiles and preserves the Jetpack Soft particle baseline. The gesture format is unchanged. On S25, change the width of a soft stroke across the 128 px diameter threshold, compare the edge and Undo, then measure editing latency.

## Where to resume

Draw pressure-sensitive Bubbles over ink. Open **Canvas actions → Edit strokes** and pick the ink by number, color, tip and diameter. Use the eye to temporarily hide it, check what was underneath, and show it again. Adjust width, color or opacity, then Cancel. Repeat and Apply. Check that the bubble remains on top and can still be relit. Verify Undo, Redo and a save made during preview. With just one mark the command is **Edit last stroke**.

The [replay code](../lib/last_stroke.dart) retains a rolling window of eligible gestures filtered to the active layer and frame. The [panel](../lib/last_stroke_panel.dart) starts at the latest mark. Apply or reset changes before selecting another. An incompatible committed edit, Undo, Redo, closing the editor or reopening ends the window. Changing the active brush preserves it. Keep the [character creator](CHARACTER_CREATOR.md) moving alongside this work.

## Milestones

| Stage | What the artist can do | Evidence to record |
| --- | --- | --- |
| M1 · Tested | Reproduce the same stroke from its saved gesture in memory | Pixel comparisons for a tap, variable pressure, tight turns, and a tile boundary. Include a stroke over existing paint. |
| M2 · Device check | Change the last bubble’s width and light direction after pen lift on the shared canvas | Before and after samples. Cancel restores the original exactly. Undo and redo treat one adjustment as one edit. Check that the underlying sketch stays intact. |
| M3 · Deferred | Close the app, reopen the drawing and edit that bubble again | Versioned project round trip, recovery and export checks. Verify that old drawings still open and that changing a preset cannot silently change existing art. |
| M4 · Device check | Select an older stroke under newer marks and adjust it | Compare the result against full replay. Measure memory, input and edit latency on dense drawings. Limit redraw to affected tiles. |
| M5 · Proposed | Use the same gesture with another material | Choose the second brush from real drawing feedback. Compare pressure response, distinctive use and sustained performance before expanding the system. |

**Why Bubbles first?** A tap tests the tip. A curve tests pressure and joins. Moving the reflection tests whether geometry and appearance can change independently. These cases reveal problems quickly, even in a tiny drawing.

## Decisions and boundaries

- One shared editor and Tip Studio. Reuse the current camera, input, history conventions and export paths where possible.
- A Bubbles gesture starts as a round drop and stretches along an open path. The artist controls width with pressure. The separate Bubble outline style remains available to custom tips.
- Keep experiments in Experimental. A factory brush needs a distinct purpose, predictable feel and [device checks](BRUSH_ENGINE.md#release-checks-for-a-default-brush). The artist chooses which similar tips to keep visible.
- Keep raster painting fast. Avoid full-canvas snapshots per stroke, unbounded history and background changes to existing art. Keep session gestures in memory only.
- Later ideas include editable graphite, raised paint with adjustable lighting, flowing water and poseable characters. Mixed SVG and raster layers are a separate open design question.

## Capture and edit limits

- Ordinary pen, pixel, library and pencil strokes on visible, unlocked paint layers qualify. Skip selections, paint-inside, mirroring, reference setups, linked color, alpha locks and live or reveal recording. Check that the gesture still belongs to the active layer and frame before publishing.
- Stop capture after 8,192 accepted input samples in a single stroke. The session retains up to 128 gestures, 16,384 samples, 256 tile references, 64 populated tile references (4 MiB of pixel data) and 1 MiB of source texture samples. Coordinates and stylus values use eight doubles including diameter per sample in blocks of 32. The sample buffers occupy at most 1.25 MiB including unused slots. Drop the oldest first. A single latest stroke can exceed the populated-tile or texture limits while staying within the original 256-tile limit. Original tiles usually share undo buffers. These limits exclude the regular undo stack, encoded texture overhead, transient replay buffers and object overhead.
- Merge sparse preimages from newest back to the selected gesture. Replay the selected gesture and every later one in order, updating their original tile references on Apply. Cap replay at 256 touched tiles across the affected gestures. Copy tiles only on first write per gesture and yield between samples. A single expensive dab can still block a frame. Cancel restores committed tiles and autosave ignores previews. Apply creates one undo step.
- Check peak and retained RAM, how often strokes fall out of the window, and the cost of replaying very long or overlapping marks. Compare CPU paint and missed frames with and without capture on the same release device. The [brush probe](BRUSH_ENGINE.md#brush-stress-tests) includes capture. Check large custom textures and low-memory notifications.

## Evidence and open issues

| Source | Observation | Follow-up |
| --- | --- | --- |
| S25 Android release, factory settings before `b68e59f7` | Jetpack Soft at 96 px was the only preset over the smooth CPU budget, at 9.55 ms p95. The previous Bubbles at 44 px measured 5.73 ms. | Check sustained strokes and stylus feel on the updated build. |
| Local Flutter benchmark at `b68e59f7` | New Bubbles at 44 px measured 2.24 ms CPU p95, median of five runs. Tight bends can show a crease in the reflection. | Inspect slow curves and fast reversals over light and dark paint. Keep phone and desktop measurements separate. |

## Progress log

- [Held Undo](../test/undo_button_test.dart) · Tapping is instant. Starting a hold takes a lightweight guide from up to 24 recent gestures, at most 49 points each. Undo swaps the actual tiles immediately. A 145 ms display mask follows a shrinking portion of the original path using the previous on-screen textures. The mask approximates the tip footprint and can miss scattered particles or tight bends. Dots, widths over 256 px, strokes affecting more than 32 tiles, replay adjustments and edits without matching history tokens skip the effect. Reduced motion also bypasses it. Rendered pixels confirm direction and exact restoration. Check frame timing and visible edges on device.

- [Undo endings](FLUTTER_LAB.md#undo-endings) · Switching paths ends the editable gesture window just like Undo. The alternative paths share history edits and keep no extra gesture lists. Verified nested forks and reopening the selected pixels. Next, measure release memory and stroke latency with six alternatives and the full capture window. Check whether switching branches during long drawing sessions affects progress playback.

- [Painter optimizations](BRUSH_ENGINE.md#fast-paths-for-overlapping-marks) · Verified replay, tile boundaries and pixel parity after accelerating opaque overlap, binary grain, pixel lines, soft and glass marks. Test session edits of earlier marks on the S25 with the new painter. Measure whether replay of a long series of large brush strokes remains responsive.

- M4 · [Session tests](../test/last_stroke_test.dart) compare editing underneath a translucent bubble against redrawing from scratch, including a later second adjustment, hiding a stroke, autosave, undo and redo. Verified eviction and replay across 150 overlapping taps. Reviewed the picker on dark and light artwork in portrait and landscape with enlarged text. Keep the session temporary. Opening older files requires no migration.

- [M1 and M2 tests](../test/last_stroke_test.dart) · Exact replay for a tap and pressure curve crossing tiles over existing ink, changed live settings, and visible non-pixel library presets at 1.75×. Verified relighting, cancel, autosave isolation, consecutive edits, undo and redo. [Editor test](../test/editor_chrome_test.dart) exercises stylus input through Apply. Reviewed the floating panel on dark and light artwork at 360, 684 and 820 logical pixels wide, including enlarged text. Physical-device performance is still open.

- `b68e59f7` · Shared drawing surface for SVG and paint, on-device brush sorting and hiding, continuous laser trail, and experimental Soap bubble tip. Committed bubble strokes are still raster pixels. The editable stroke milestones above are open.

For each session, update the current stage and next task at the top. Add the change, commit or file reference, evidence, remaining concerns and any decision that changed. Keep the [work board](WORK_BOARD.md) as the project-wide index.
