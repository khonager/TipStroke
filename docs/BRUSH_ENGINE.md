# Brush engine

## Pending ink

A thin accent line follows the newest pointer position when the selected mode or layer needs a neutral guide. It uses a separate paint boundary clipped to the document and selection. The last raw position only extends the guide. The brush still receives the complete stabilized path. Standard keeps whole stamps and the other scheduling modes retain their exact cursors.

At two tile widths and above, guided stamp input gets a frame before the first expensive impression. Later pen contacts can queue while lifted work finishes, using the same ordered admission rules as Viewport. This threshold schedules work and does not change diameter, spacing or output. Standard can still spend a long time inside a single impression. A passive menu can open while work is pending. Actions requiring committed pixels wait for the transaction.

After 220 ms the Layers control shows processing status. For multiple contacts it reports the percentage of complete strokes in the current batch. Adding or cancelling a queued stroke changes the denominator. Each stroke can require a different amount of work. An isolated stroke has no time estimate. The status clears on completion or cancellation and is excluded from artwork, history and exports.

In development, open **Canvas actions → Brush rendering → Eight strokes + timeline**. For rows that use the orange guide, the JSON field `phases.orangeTrail` counts inputs, coalescing, paints and clears. The first and latest input ages in each painted batch are sampled in microseconds up to the Flutter overlay paint callback. Physical display latency and completed brush pixels are separate measurements. Compare these ages with the frame gaps and lift-to-commit debt on the same device.

## Coverage across pen lifts

The optional Studio field `buildUp: false` selects maximum coverage for the same pigment across strokes. Missing values keep existing blending. The setting travels in the brush snapshot, preferences and exported tip. It applies to drawing with texture-capable tips, independently of eraser behaviour. The existing Ink `accumulate` flag controls dabs within one stroke when layering is enabled.

[Even paint](../lib/even_paint.dart) reads matching RGB directly from the paint layer and uses the greater of the stored and incoming alpha. A different pigment still blends over existing paint. The painter applies reference alpha before comparing coverage so repeated strokes respect feathered edges.

On a mixed background, the painter keeps the underlying colour and the last pigment with its coverage in copy-on-write 16 × 16 blocks. A stronger pass blends against that original colour. This lets a stroke centre cross a softer edge without leaving a pale outline. Repeating the same path with fixed pressure and canvas grain leaves the first stroke unchanged. Moving the path, changing the pressure response or shifting the texture can still cover a pixel more strongly.

Undo, cancellation and editable replay follow the matching tile version. [Editable projects](PROJECT_FORMAT.md#paint-coverage) preserve compressed blocks across saves and exchange. Single-colour paint on transparency needs only its existing pixel alpha. Previously flattened mixtures have no recoverable undercolour.

### Graphite retrace check

The [pixel comparison](graphite-coverage.png) uses Ink with 35% hardness, fixed width and opacity, and Graphite at 40% depth anchored to the canvas. A horizontal line is saved over an opaque fill on the same layer. After reopening, four separate strokes retrace the same path. On a 432 × 344 canvas the first and fifth passes matched at all five sizes. A perpendicular stroke matched the crossing rendered by `6ff3b01` at each size. At 11 and 96 px, five slightly offset passes also matched the strongest individual pass in the measured green channel.

Run `./tipstroke test test/graphite_overlap_test.dart` for the built-in recipe. Set `TIP_FILE` to an exported tip path to test the original brush, and `PROOF_DIR` to an existing directory to collect the full first-pass, retrace and intersection buffers. The printed byte count includes compressed coverage files and their manifest entries for one saved generation. The 11 px example used about 5.4 kB. Cost varies with the mixed area and the detail in the underlying paint.

## Fur and Fire

The optional INK package field `plume` holds the kind, relative length, density, bend, width, variation and optional opaque tint. Older readers may fall back to ordinary ink. The original Fire stamp retains its own ID. [Tip Studio](BRUSH_LIBRARY.md#fur-and-fire) exposes both styles and their settings. The painter uses the same brush snapshot for custom tips, samples and replay.

[Plume strokes](../lib/plume_tip.dart) sample at fixed distances and seed variation by dab index. Fur waits for the first segment to orient its roots. A soft undercoat and groups of fine, tapered hairs share curvature. Fire layers rising curves with a hot center, translucent outer edge and scattered sparks. Each sweep clips scanlines to the page and reuses a writable tile until a boundary. Selections and restricted layers use ordinary pixel writes. [Tests](../test/plume_test.dart) compare both paths across sparse and dense input, package exchange, taps, cancellation and undo.

Run `flutter run -t tool/plume_review.dart` for the manual [tablet comparison](fur-fire-tablet.webp). Tap a row to inspect the controls. The 98 px curve uses 97 simulated samples. On Xiaomi 23043RP34G, Android 14 debug, single whole-curve CPU times in milliseconds were Velvet 146, Fox 58, Silk 57, Wool 64, Bonfire 48, Blue gas 30, Wildfire 33 and old Fire 319. Velvet ran first without warmup. These exclude presentation and do not predict stylus latency. Check large sizes, tight turns and real pressure on release hardware.

## Brush Lab

The permanent lab runs one of three independent Soft Spray experiments or compares two choices against one gesture (up to 256 samples), a 48-sample curve or a 48-sample sweep. Both canned paths ramp pressure and tilt. A new gesture replaces the last gesture for that experiment or A/B. Only the active mode renders. Switching back reconstructs the mark from its input. The pad is 384 × 240, with a 360 KiB RGBA image per side. Snapshots, readbacks, renderer tiles, shader intermediates and temporary buffers add memory. Closing releases the images and invalidates pending work. There is no project history or disk cache for Lab input.

All library tips use Sketch. Only factory Soft Spray (previously Jetpack Soft) can redirect its generated particles to the two experiments. CPU coverage stores a 90 KiB alpha plane, factors the Gaussian into horizontal and vertical weights and skips contributions below half a byte. The Flutter fragment shader processes up to 16 ordered dabs per pass, sampling the previous image and rounding alpha after each dab. Both paths assume a transparent, single-color target. The regular editor still needs its tiled CPU data for device-independent blending, selections, undo, replay and exports. GPU work can parallelize independent pixels, but transfers and synchronization can erase the gain.

The report measures elapsed paint time per batch of up to two points including stroke completion, last snapshot time and final pixel readback separately. Preparation, UI presentation and actual input latency are outside the paint timer. Shader timing includes offscreen image creation and depends on the Flutter backend. Repeat warmed tests using the canned paths. Do not compare these numbers directly to Stress v2.2. The diff counts pixels with any changed premultiplied RGBA channel and reports the largest channel delta. [Local pixel tests](../test/brush_lab_test.dart) on the curve at 16, 96, 512 and 65536 px matched the original CPU output byte for byte with CPU coverage. The test shader differed by at most one level on this host. Device evidence is pending.

A local Flutter debug run at 96 px measured paint p95 of 15.46 ms original and 2.39 ms CPU coverage on Curve, then 28.40 ms and 4.12 ms respectively on Sweep. Each path used one warmup and four measured passes, two points per batch, 96 measured batches per choice. Tests were running concurrently on this host. Treat these as directional evidence only. They exclude upload, readback and presentation.

## Glass finish

An optional material map on a ribbon stores body opacity, rim, shine, reflection width, light angle in degrees, curvature and optional opaque tint. Without a tint the renderer uses current ink. The ribbon depth mask evaluates the nearest segment against the original pixels, avoiding internal caps. Older ribbons and soap bubbles keep their shading paths. [Round-trip tests](../test/brush_configurations_test.dart) cover five bundled finishes, copying and reopening. Run `python3 tool/build_experimental_brushes.py` to rebuild the Experimental asset.

## Shared editor (Flutter)

Android and iOS use the same sparse tile painter in `lib/sketch.dart`.
**Create tip** opens the same Tip Studio used to tune, duplicate and edit
library brushes. The Jetpack name identifies a preset family in this editor.
`LibraryBrush` resolves old package fields to a stroke style when loading.
The painter uses the active tip's coverage, spacing, edge and stamp settings.
Changing the style leaves the reset preset intact until the owner explicitly
replaces that default. Brush exchange writes only the selected style in its
compatible package version.

[Tip Studio](../lib/brush_library_panel.dart) resolves controls to the existing drawing primitives internally. [Slider definitions](../lib/studio_controls.dart) are shared with Quick Adjust. Per-tip pins, linked numeric endpoints and accent mixing are optional `studio` fields. Control visibility and the named texture shelf are local editor preferences. Individual tip packages contain their own masks so edits, export and replay remain independent. [Package tests](../test/studio_texture_test.dart) compare painted pixels after exchange.

The Pixel engine stores `pixelMode` (pencil, line or dither) on an INK package. The editor equips a library tip for every stock pixel ID, including on small drawings. The renderer follows its current mode. Stock pixel tips share dock size and opacity. Copies and erasers have their own settings. The Flutter preferences flag `editablePixelTips` distinguishes saved edits from placeholder presets written by earlier versions. Older readers that ignore this field may draw custom pixel tips as ordinary ink. [Template tests](../test/studio_templates_test.dart) compare sample pixels and saved settings for every factory brush.

| Desired mark | Starting point | Built-in examples |
| --- | --- | --- |
| Continuous pressure line, or repeated solid, graphite or soft particles with adjustable buildup | Placement and Ink texture | Jetpack Round, Stamp, Graphite and Soft |
| Imported shape, repeating paper pattern, scatter or varying stamp orientation | Tip shape, Texture and Stamps | Manga tones and hatching, Calligraphy |
| Upright point transitioning into broad side shading with paper tooth | Pencil shading | Pencil |
| Single-coverage soft shading | Edge hardness | Airbrush, Hard airbrush |
| Continuous solid strokes with pressure taper | Placement → Line | Ink |
| Directional strands or rising flames | Effects → Fur or Fire | Fur, Fire |
| Round translucent tip with reflected highlights and a tinted rim | Effects → Soap bubble | Bubbles |
| Closed glossy contour shaded at lift | Effects → Bubble outline | Custom tips |
| Continuous pressure-sensitive glass ribbon | Effects → Liquid glass | Liquid Glass |
| Grid-aligned cells with no antialiasing | Pixel grid | Pixel pencil, Pixel line, Dither |

Choose by the intended mark for both shipped and user-created brushes.
Select optimizations by the actual settings and paint operation, never by
preset ID. Preserve pressure, tilt, grain alignment and overlap behavior.
Compare pixels against the general path before adopting a shortcut. A large
brush should not silently lose detail to meet the frame budget.

### Continuous strokes

New tips start with continuous placement. **Advanced → Placement → Stamps** enables deliberate spacing. Older stamp packages and particle tips retain their authored spacing. The optional `separateStamps` flag can also request continuous coverage on a shaped tip. The old Gaussian particle flag remains readable.

For an image or procedural texture, existing stamps keep their grain fields. Other compatible tips can store those fields under `texture`. `CANVAS` retains document coordinates. `START` subtracts the initial contact, and `PATH` projects onto the current tangent and normal with accumulated travel in document pixels. `STAMP` preserves the old local origin of an individual impression. Sweeps and dabs share the mapping. The untextured path needs no tile sampler. Existing raster tiles are untouched.

[Round strokes](../lib/continuous_stroke.dart) sweep a disk between consecutive contacts using each sample’s pressure, tilt, size and speed. A tapered segment follows the tangent between its two disks. The painter bounds work by scanline and sparse tile, keeps the greatest coverage per pixel within a stroke and composites against the original tile. Airbrush erasing uses the same sweep on raster layers and photo masks, with an independent eraser opacity. Brush buildup, flattened nibs and graphite retain their own contact math with step size bounded by the speed-adjusted footprint. [Renderer tests](../test/continuous_stroke_test.dart) compare tapered outlines to densely sampled disks and the airbrush to its radial falloff.

Pencil uses the narrower contact at the two ends of each input segment to increase spacing during shading. Small changes in live tilt are filtered before capture. The upright point stays crisp. Tilting softens the rim and exposes more of the paper grain, especially at light pressure. Saved tilt calibration and gradual mode still control the transition.

For wide Pencil dabs the painter computes coverage for each of
the 256 paper values once per dab. Interior runs reuse those values and
the last exact color blend for each paper value and destination. Over paint, the strongest
coverage still blends against the original stroke tile. Skip an overlapping interior only when its previous coverage and minimum grain opacity dominate the new dab. Clear the cached ellipse and full-sheet coverage at stroke end. The rim, selections,
erasers and constrained layers retain the general pixel calculation.

## Cooperative stamp scheduling

[ProcessingTrail](../lib/processing_trail.dart) budgets up to 8 ms per
frame for freehand extensions, reduced to half a refresh interval on
faster displays. On timeout the stamp loop yields **between** impressions
and resumes the original segment, preserving pressure, speed, phase,
mask ordering and one editable input sample. The thin guide is a painter
overlay. Only full-quality dabs enter tiles. A burst queues up to 32 stamp
samples plus a stabilized endpoint, with synchronous backpressure at
capacity. Other freehand tips keep the four-sample bound. Pixel tools,
rulers, erasing and live or reveal recording bypass the queue.

After a partial segment, ordinary pen release can drain over subsequent
frames. Outside the [Viewport exceptions](#interaction-during-viewport-completion), a new pointer contact, command, resize, backgrounding or editor exit
flushes released ink before mutations. Cancellation during contact drops
unfinished work. A contact serial prevents stale callbacks from committing
a replacement stroke. The last batch commits a single undo step and triggers
normal recording and saving. No idle polling or worker is started.

Private Flutter debug test on a 768 × 512 document with supplied masks,
six rapid 280 px zigzag moves and two samples per pump. Median host ms from
stylus down to first frame callback, three passes per case, before → after.

| Tip | 16 px | 96 px | 512 px |
| --- | ---: | ---: | ---: |
| Lightpen | 68 → 33 | 36 → 24 | 52 → 20 |
| Wheatgrass | 31 → 23 | 80 → 24 | 269 → 30 |
| Splatter 1 | 43 → 25 | 172 → 21 | 203 → 19 |

These measure frame submission in a simulated event stream, excluding
display presentation. All 27 finished buffers matched. A separate screenshot
check looks for green ink versus the coral guide. The first frame contained green at 96 and 512 px. At 16 px it appeared in the second frame in both builds. Frame submission alone
can precede visible color. At 512 px, Splatter 1 still took about 4.4 s
to finish the entire burst. A single large mark, overflow or a new contact
can still block input in the default mode.

### Experimental scanline scheduling

Set `Sketch.sliceLargeStamps` between contacts or start Flutter with
`--dart-define=TIPSTROKE_SLICE_DABS=true`. The default remains off.
This is transient editor state. The document, tip and editable gesture
formats carry no scheduler configuration. An ordinary dynamic stamp pen
can yield inside both the textured image and general scanline loops,
including the initial tap and a direction-dependent first impression.
After canvas and selection clipping, at 32,768 candidate pixels or more
check elapsed time about every 4,096 candidates, at least one row and
at most 64 rows per check. This is a soft deadline. A wide row, dual
mask work, allocation, dirty upload and the final commit can exceed it.

The cursor saves the next row, remaining impression count, mirror copy,
paint amount, pigment and wet state. It regenerates the seeded transform.
No repeated wet pickup, interval advance, secondary path movement or desk
mark occurs on resume. Rows already visited contain final-resolution ink.
The waiting point or line is transient. Cancel rolls back all touched tiles.
Finish without a deadline drains the cursor. Small stamps and specialized
pencil, solid spray and non-stamp paths do not acquire an intra-dab cursor.

Median host milliseconds to first frame callback after a stylus tap with
immediate lift in a Flutter debug editor, 1024 × 768 canvas, three passes
after warmup. The private harness compared all RGBA bytes with 2f742b4.

| Source | 96 px | 512 px | 1024 px | 4096 px | 65536 px |
| --- | ---: | ---: | ---: | ---: | ---: |
| Wet round | 20.0 → 21.4 | 34.9 → 13.8 | 64.1 → 13.9 | 70.9 → 12.2 | 63.2 → 12.8 |
| Smooth image and grain | 19.4 → 20.0 | 41.5 → 14.0 | 71.0 → 13.1 | 76.6 → 12.0 | 72.9 → 12.9 |

All 30 measured taps matched. At 65536 px textured, median maximum callback
gap fell from 72.9 to 24.1 ms, but complete host drain took 76.9 versus
74.0 ms with simulated pumps. Frame callbacks do not measure presentation
or guarantee ink at the contact point yet. Check physical devices before
changing defaults. Compare the same captures with queue depth, first visible
ink, total drain, memory and interruption by a new contact. A throughput
prototype should isolate disjoint tile work and preserve dab order with a
barrier for wet pickup and secondary history. Any faster overlay must stay
out of undo, saved paint and export.

### Development selector

Open **Canvas actions (…) → Brush rendering** in debug builds or an
unstable Android dev APK or TestFlight archive compiled with
`--dart-define=TIPSTROKE_INK_EXPERIMENTS=true`. Standard stays selected
unless explicitly changed. Choices apply between strokes, only in this open
drawing. The renderer remains local and uses no idle timer.

For an exact comparison, open the selector once, choose a mode, draw a short
freehand stamp stroke, then reopen it and select **Compare last stroke**.
Use an unlocked raster layer, constant brush size, no selection, symmetry,
guide or recording. Compare before undo, editing, switching layers or closing.
**Copy results** copies a text summary only. There is no logging service.
A single in-memory stream retains at most 8,192 stabilized document samples
with device event times, pressure, tilt, direction and filtered speed before
queueing. The editor retains its usual editable gesture and 256-tile bound.

The comparison verifies the accepted contacts in order, ignoring the same
sub-0.05 pixel moves as the renderer. It replays the captured stream,
including the stabilized release endpoint, through each real scheduling
queue using the original brush, document diameter, color, seed and pigment
under the stroke. Each scratch layer borrows untouched tiles with copy on
write. The counter includes all ARGB differences on the union of touched
tiles against the actual committed layer. One run ends before the next
begins. Cancel abandons scratch work at a yield. An indivisible Standard
stamp can delay cancellation. Replay paces input for safety, so its duration
is unsuitable for comparing device latency. The reported Frame and Finish
times belong to the original gesture.

This starts after Flutter dispatch and the common input filter. The Android
and Apple embeddings in the pinned SDK forward current contacts without
expanding every historical or coalesced sample. Tied events can yield a
stationary stabilized point. No missing platform input is reconstructed.
An overflow drain can reset the raster cursor's speed to an older input.
Shape Hold now reads speed directly from the filter before elastic fitting.

For a short device check, choose Standard, then tap a wet stamp on an empty
top layer at 1024 px. Undo. Try the same tap with Sliced and Live preview.
Repeat with one short fast textured stroke at the same zoom. Warm up once
if possible. Reopen the selector to compare the last completed stroke per
mode. Frame starts at the editor's stamp handler just before Sketch.start
and ends at the next Flutter post-frame callback. Finish starts in the lift
handler and ends after Sketch.finish. Neither includes screen presentation.
The per-mode measurements reset on editor close. For build and raster
timings, enable Diagnostics and copy the report after the trial.
Tip Studio's CPU stress harness bypasses this interactive scheduler.

### Live preview and exact painting

`Sketch.inkMode` defaults to Standard. Sliced uses the intra-dab cursor.
Live preview uses the same cursor but reserves most of the first interval
for feedback. Dynamic pen input gets a quarter of the normal raster budget
(2 ms at 60 Hz). The post-frame drain uses the normal refresh-aware budget.
All deadlines are soft. No idle polling, additional workers or extra
persistent image surfaces are required.

The painter draws one translucent pressure-width path over pending samples
in document coordinates, clipped to the paper and active selection. Very
large preview widths compress toward 96 logical pixels to leave context
visible. This is a guide in the current color. It does not simulate the
texture or predict blended color. Alpha locks, clipping sources, reference
layers, symmetry and other restricted cases keep the coral guide.
The full-resolution stroke alone enters paint tiles. The preview vanishes
as the queue drains and is rejected on cancellation or contact replacement.
All modes fence a subsequent edit or contact before accepting it. The fence
can still block while final pixels catch up.

- **Visible first** maps screen corners back to the paper at contact, clips
  the bounding rectangle, and visits exact rows around contact first on
  eligible large dry image impressions (32,768 candidate pixels or more).
  The row permutation is frozen until that impression completes. It never
  discards an offscreen row. Wet reservoirs, dual masks and selections keep
  ordered Sliced traversal. This is a priority experiment. It does not
  duplicate the whole canvas into a screen-resolution bitmap.
- **Shape preview** uses the same budget as Live preview. A transient 48 × 48
  primary mask with 31 nonzero alpha levels is drawn in one atlas batch with
  nominal spacing, pressure, tilt and rotation. Extremely dense paths fall
  back to the continuous trace after 96 candidate stations. Preview widths
  stop at 144 logical pixels. The preview cannot predict exact phase on a
  partially completed segment, scatter, grain, secondary masks, pickup or
  luminous color. The atlas is released on drain and cancellation.
- **Frame first** queues the initial dynamic stamp and moves before raster.
  It submits the pressure trace first and drains exact work after the frame.
  The bounded queue accepts 128 waiting samples before synchronous pressure
  relief, as in Viewport, versus 32 in the other stamp paths. A stabilized endpoint can append
  one more on release. Forced drain, rapid new contacts and large backlogs
  can still delay input. No idle worker is kept running.


Run the [opt-in comparison](../test/ink_comparison_test.dart) with
`./tipstroke test --no-pub --dart-define=TIPSTROKE_INK_BENCH=true test/ink_comparison_test.dart`.
The host test uses explicit stylus pressure bounds of 0 to 1. Flutter’s
synthetic pointer defaults of 1 to 1 produced constant pressure in the
earlier harness. After warm-up, three repetitions per combination yielded
108 final buffers, all byte-identical to the corresponding Standard runs.
For a separate wet 65,536 px tap the central 64 × 64 pixels of the first
submitted frame contained green feedback in Live preview, Shape preview
and Frame first only. Every mode reached 4,096 green pixels after draining.

Host debug medians in ms, in order of first Flutter callback, maximum gap
including the first, time from lift through observed completion, and total
through the last pump. The script sends lift after the first pump returns.
Blocking the initial contact delays lift itself, so a low finish time alone
can be misleading. Simulated frames exclude physical presentation and do
not wait for display refresh.

| Tip and diameter | Standard | Sliced | Live preview | Visible first | Shape preview | Frame first |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Wet 96 | 11.1 / 20.5 / 0.8 / 31.4 | 12.2 / 19.7 / 0.7 / 34.0 | 11.4 / 16.5 / 0.8 / 28.2 | 8.1 / 14.3 / 0.6 / 22.6 | 7.2 / 14.3 / 0.6 / 21.3 | 4.6 / 16.2 / 0.6 / 21.3 |
| Wet 1024 | 50.3 / 50.3 / 1.0 / 69.9 | 14.2 / 23.4 / 38.8 / 63.3 | 8.9 / 20.9 / 43.1 / 58.6 | 12.9 / 19.9 / 41.9 / 63.7 | 7.1 / 20.8 / 43.4 / 62.0 | 4.3 / 21.9 / 50.2 / 62.9 |
| Wet 65536 | 54.1 / 54.1 / 0.9 / 73.2 | 17.9 / 23.8 / 70.3 / 96.1 | 6.7 / 20.4 / 51.1 / 67.9 | 13.4 / 21.1 / 38.0 / 59.9 | 8.7 / 19.5 / 49.0 / 66.2 | 5.1 / 21.9 / 72.7 / 87.8 |
| Texture 96 | 16.4 / 22.8 / 6.8 / 39.2 | 14.6 / 19.2 / 1.1 / 32.1 | 7.0 / 14.3 / 6.0 / 21.8 | 13.8 / 21.8 / 0.7 / 35.0 | 7.6 / 15.2 / 6.9 / 22.4 | 3.7 / 20.5 / 18.5 / 31.7 |
| Texture 1024 | 106.6 / 106.6 / 1.2 / 170.6 | 14.6 / 20.2 / 134.9 / 157.9 | 6.0 / 19.7 / 117.3 / 132.3 | 15.9 / 23.1 / 193.9 / 218.4 | 6.0 / 18.5 / 122.6 / 137.0 | 3.8 / 21.3 / 144.7 / 158.7 |
| Texture 65536 | 66.3 / 66.3 / 1.0 / 88.9 | 13.1 / 19.9 / 44.7 / 65.7 | 5.6 / 18.4 / 44.6 / 58.7 | 12.4 / 20.3 / 48.3 / 69.2 | 6.4 / 19.3 / 44.8 / 60.0 | 3.5 / 18.8 / 57.5 / 69.6 |

The median sampled increase in whole-process RSS for Texture 1024 was
3.0, 5.2, 2.7, 7.1, 5.0, 6.6 MiB in column order. Flutter, GC, previous trials and uploads
share the same process. These are rough observations. Repeat in separate
release processes before inferring a memory advantage.

A private feasibility run painted the same three stylus events on a clear
1024 × 768 scratch surface. Median full paint time for a 1024 px brush was
52.3 ms for an imported luminous stamp, 130.2 ms for wet paint and 149.3 ms
for a textured dual (three host debug repeats). This already exceeds the
frame budget before uploading a preview and painting the actual document.
A screen-sized RGBA buffer alone costs about 11.3 MiB at 1170 × 2532.
This ruled out synchronous full-screen duplication.

### Viewport worker

**Canvas actions → Brush rendering → Viewport** first submits a pressure
trace. A Dart isolate can then show reduced brush paint while the original
ordered engine completes. Try a large textured stroke and **Compare last
stroke** before editing. This compares final pixels. Standard stays selected
unless changed explicitly.

[ViewportInk](../lib/viewport_ink.dart) takes the inverse paper camera at
contact. A power-of-two sample step accounts for physical density, zoom
and a 256 × 256 limit on the visible crop. With paint on the layer or a
brush radius spanning the viewport, the limit is 128 × 128. Only the
sampled footprint is copied. The worker uses the actual pressure, tilt,
speed, color, seed, intervals and document travel. The paper transform
rotates and clips the result. Pickup outside the crop, subpixel texture,
reconstructed coverage over old pigment and overlap with partially
painted tiles remain approximate. No preview pixels enter the project.

The worker accepts one packet at a time. It checks a 5 ms budget between
slices and sends dirty tiles. An unsliced impression can take longer.
At most four current and four incoming 128 × 128 textures carry 512 KiB
of BGRA payload. Transfers, a retained display list, masks, brush state and
the worker heap add memory. A partial first stamp cannot replace the guide.
A display list bridges up to two paints over pending uploads for the same
contact, layer, cel and revision. Cancellation and forced drain discard it.

A busy launch, footprint under three sample pixels, masks over 1 MiB,
selection, restricted layer or preview queue over 128 pending samples
leaves only a guide. Exact input keeps independent backpressure. New
contacts and commands can still force synchronous completion. There is
no idle worker, native display-resolution guarantee or GPU kernel.

Run `./tipstroke test --no-pub --dart-define=TIPSTROKE_VIEW_BENCH=true test/viewport_editor_test.dart`.
The [editor test](../test/viewport_editor_test.dart) sends stylus events,
compares accepted samples, seeds and every layer pixel. All 32 matched
Viewport runs agreed with Standard at fit and 3.09× zoom with 0.297 rad
rotation. [Worker tests](../test/viewport_ink_test.dart) cover textured,
luminous and wet paint, dual masks and cancellation. A 40 × 40 readback
saw green in frame one for Viewport and frame two for Standard in all
eight pairs. All four huge cases showed worker paint on frame two.
A short stroke can finish before a worker image arrives. The selector
and copied comparison report the worker frame count, including zero.

Host debug medians over three repetitions on an 896 × 640 document at fit.
Times in ms cover the first Flutter callback, longest callback gap, lift
through completion and total through the last pump, respectively. Each
pump includes a 2 ms real yield for messages. This does not measure
physical display latency. A slow initial contact delays lift itself.

| Tip and diameter | Standard | Viewport |
| --- | ---: | ---: |
| Image 96 | 14.1 / 16.8 / 16.5 / 30.1 | 7.8 / 25.8 / 18.2 / 33.0 |
| Image 65536 | 45.1 / 45.1 / 15.8 / 62.2 | 7.5 / 22.6 / 47.0 / 62.9 |
| Wet dual 96 | 17.4 / 18.1 / 16.4 / 35.7 | 7.8 / 21.3 / 12.4 / 29.0 |
| Wet dual 65536 | 88.1 / 88.1 / 19.0 / 108.4 | 7.0 / 22.2 / 135.9 / 151.5 |

Peak sampled process RSS for these large wet dual cases was 413.4 and
430.6 MiB. They ran in sequence in a shared VM with other tests, so this
difference includes GC and previous trials. Check memory, catch-up after
lift and frame pacing on hardware before changing any defaults.

The existing Soft Lab fragment shader handles a single Gaussian family.
No native raster kernel currently implements the shared brush semantics.
Parallel wet reductions can reorder floating-point sums and tiled mask
visits can change secondary cache eviction. Keep sequential
wet pickup and secondary history until equivalence is proven.

### Interaction during Viewport completion

In the earlier Viewport implementation, the next pointer down and the
editor's outer pointer listener could each force all remaining work to
finish in that event handler. This included a navigation gesture. A
short median lift time did not reveal the cost paid by the next contact.

The 220404396 Android stress probe then reported 17 µs each for next
down and pan and a 27.36 ms peak callback gap during the two-stroke
probe. Both strokes still took 1193 ms to finish. A subsequent Android
not-responding report prompted a longer continuous test. The two-stroke
probe never reached the synchronous overflow at contact six.

### Sustained Viewport input

A [12-contact widget regression](../test/ink_sustained_test.dart) sends
169 stylus events including a cancelled contact and then pans before
the next frame. On 880a8e8 this forced eight complete transactions during
dispatch. The worst host handler took 406 ms. With the queue change no
stroke completed inside dispatch, and observed peak times were 7–11 ms.
Every intermediate layer matched serial Standard through undo and redo.
In a concurrent debug suite some gaps during completion still exceeded
100 ms. Neither this timing nor Android's two-stroke report can identify
the cause of a particular system ANR without a device trace.

**Queued commits and editor layout.** A completed Viewport contact still
publishes pixels, captures replay and requests the usual save. When another
already lifted contact is waiting, an unchanged undo/redo/branch state
can reuse the current editor controls. The paper has its own repaint signal.
The last change, a history button transition, an open dock group, layers,
books, timeline and live recording retain full updates.

Run `./tipstroke test --no-pub --dart-define=TIPSTROKE_BURST_SIZE=512 --dart-define=TIPSTROKE_BURST_WIDTH=715 test/ink_sustained_test.dart`
and repeat with 2048 and 1440. The height for these overrides is 900
logical pixels. Each pump requests a frame and leaves 8 ms for real worker
events. Previously a post-frame callback alone could wait for unrelated
work and several callbacks could then share the same frame. Do not compare
those gap percentiles directly with the updated test.

Linux x64 Flutter debug compared 4c5adbf and this change in alternating
order, twice per size and build. Dart VM timelines showed repeated dock
layout between commits. Median cumulative root layout during drain fell
from 944 to 355 ms over four traced runs. Build and layout intervals nest.
The first commit can still include image decoding and JIT compilation.
In a separate four runs per build without profiling, the median of each
run's longest callback gap fell from 414 to 223 ms, median p95 from 145
to 138 ms and median drain from 1672 to 1395 ms. Median sampled peak
process RSS was 508 and 504 MiB. Individual runs varied and the largest
pre-drain dispatch outlier was 307 ms in the candidate, before the first
commit. This change targets repeated UI work during drain and does not
establish a memory reduction or a physical device latency bound.

Viewport captures each admitted ordinary pen contact in document space,
including its scale, pressure, speed, tilt, bearing, time and stabilized
endpoint. A follower hands its [queue](../lib/ink_sample_queue.dart)
directly to the scheduler. One exact stroke owns the live layer at a time.
The next wet brush samples the previous committed pigment. After 2048
outstanding points, sealed 512-point blocks can move asynchronously to a
private scratch handle unlinked before the first write. Each sample uses
six doubles and an integer time. A failed write keeps the source in RAM.
A lost page is retried before cancelling unfinished transactions with a
visible error. Cancellation and disposal close the scratch handle. This
is transient storage, never part of the document, replay or crash recovery.

A new contact can wait behind up to 128 followers or 8192 queued follower
samples. At saturation or during a conflicting command, the editor
warns before admitting another pen instead of draining all work. These
bounds apply to admission only. An admitted gesture keeps every point.
The temporary trace shows at most 128 recent samples on each of the
latest 16 followers. Earlier queued paint can temporarily disappear.
The worker may yield to a trace under load. Full-resolution paint retains
every impression. Pan, pinch, rotation and opening Canvas actions remain
available. Incompatible gestures such as a change to an inverted stylus
can require waiting. There is no general guarantee for every editor tool.

Undo, layer commands, ordinary brush and color changes, export and save
before exit wait for ordered completion. When vsync stops, bounded timer
turns can finish released work while the OS permits execution. Killing the
process can still lose pending work. The local editor log rate-limits
diagnostics for waits, raster turns or commits over 250 ms, without
recording content. Device reports include scheduler queue and raster-turn
peaks. Standard and the other modes keep their scheduling.

Run `./tipstroke test --no-pub test/ink_queue_test.dart test/ink_navigation_test.dart test/ink_fidelity_test.dart`.
Editor checks include three back-to-back wet dual gestures, palm rejection,
cancellation, handover during contact, queue limits, backgrounding, a layer
command, additive ink, editable replay, undo, redo and reopening.

The automated comparison repeats the huge wet dual burst on a separate
paper, lifting immediately and reversing direction in a second down, move
and up, then panning 7 × 5 logical pixels with the middle mouse button.
All events arrive before the next frame. The nested `interaction` record
compares the two-stroke sequence against Standard, including input order,
two commits, two undo steps and exact pixels. It also records queued input,
visible trace paints, whether pan moved before completion and the cost of
each handler. A successful comparison can still have severe stalls.
The main single-stroke series stays separate. The report adds the worst
completed lift and callback gaps from lift through the first callback
after commit. `finishUs` measures synchronous Sketch finalization.
`lastCommitToSettledUs` includes waiting for subsequent Flutter frames
and uploads. The scratch paper has no real gallery, recorder or autosave.

Host debug medians in milliseconds from three quick runs per build using
the same probe on 6a30618 and this queue. The comparison checks two
contacts on a rotated wet dual at 65536 px. Both versions matched Standard
on every input and final pixel check.

| Viewport | Second down | Pan | Peak callback gap after lift | First lift to both commits |
| --- | ---: | ---: | ---: | ---: |
| Earlier | 94.85 | 89.06 | 190.93 | 184.17 |
| Queued | 0.56 | 0.07 | 24.21 | 466.88 |

The queued gesture drew a trace for 13–16 frames. Both exact finish calls
each took 0.078–0.097 ms. The last commit to settled callback took
12.8–18.3 ms. Yielding reduced blocking at the cost of longer total drain.
Host test pumps, readbacks and debug code do not predict display latency.

### Exact dual-mask sampling and host measurements

A profile of the original Flutter debug CPU loop found 513 of 977
exclusive samples in mask and grain samplers on a dense pair of fixed
screens. Smooth images, clamping and light compositing dominated the
other textured cases. These changes apply to the shared Sketch renderer,
including the ordered worker, the editor and editable replay. Standard
remains the default. There is no new display surface, size restriction,
resolution change, extra tile cache or reordered wet pickup.

- An unfiltered square grain with a power-of-two period equal to its
  width has exact integer addressing. Fetch its secondary weight once
  per pixel across repeated impressions. A hard round secondary can use
  the same radius test and weight directly. Smooth, shifted, moving
  and rotated grains still use their own sampler.
- Full-influence independent Multiply and Darken cannot deposit pigment
  in a fixed primary hole. When all possible 64 px mask blocks fit, the
  hole requires no secondary visit. The page bound applies only to
  unmirrored document-space contacts. A larger leased worker contact
  still enters the original FIFO blocks after the geometric test, in
  order, even at a hole. Hard Mix can paint where either input is zero
  and does not qualify. A saturated secondary byte remains saturated
  under both supported accumulation laws until eviction.
- [Fixed grain tests](../test/ordered_ink_test.dart) compare doubled
  nearest textures that force general sampling against unit grids, both
  below and above the 48-block cache limit. Cover partial alpha, skipped
  areas, reversed paths, Multiply, Darken, Hard Mix, undo and redo.
  Run `./tipstroke test test/ordered_ink_test.dart test/grain_columns_test.dart test/stamp_blending_test.dart`.

**Host CPU measurements.** Two independent Flutter Linux x64 debug
processes per version ran in old/new/new/old order against 08deccb.
Use the [device comparison paths](../lib/ink_cases.dart), the same
pressure, seed and clear tiles, Standard Sketch from start to finish,
with hashing outside the timer. Medians in ms cover 22 timed gestures per
version after seven warmups per process. The dual screen is Manga hatching
plus Manga dots 50% with Darken. The final hashes for this sweep and
Wet Mix matched the corresponding Xiaomi 220409632 buffers. The three
other imported presets used the same private local sources on both host
versions but their starting reference hashes differed from the device.
No third-party textures are checked in.

| Tip and diameter | Previous | Revised |
| --- | ---: | ---: |
| Screen pair 512 | 112.38 | 13.92 |
| Wet Mix 512 | 146.11 | 99.34 |
| Lightpen 512 | 186.55 | 89.16 |
| Wheatgrass 512 | 122.61 | 98.75 |
| Paper Daisy 512 | 70.05 | 26.01 |
| Flat Bristle 512 | 39.21 | 28.86 |
| Ridged nib 1024 | 25.32 | 16.27 |
| Oil and ridged nib 65536 burst | 99.37 | 76.14 |

The 96 px wet dual was slower in this mixed run (6.42 to 8.17 ms).
In a dedicated repeat with 60 warmups then 61 measured gestures per
process, the medians over 122 trials each were 5.02 to 4.15 ms for that pair, 0.79 to
0.62 ms for the 16 px oil and 2.92 to 2.29 ms for the 16 px texture.
All 11 job hashes matched. Two overlapping colors at 170 px also
matched across 41 private originals, seven independent imports and
the screen pair with immediate and forced resumptions.

**Editor measurements.** Eight alternating 512 px stylus strokes with
varying speed, tilt and pressure arrived before the first pump in a
rotated 768 × 512 DrawingPage. One warmup and two timed bursts per
process, two processes per version. The host targeted 16.67 ms pumps.
Times below are means in ms. Raster is the worker paint loop, commit
runs from first down until all eight edits are present. The separate
close wait follows the undo and redo checks and includes recorder writes.

| Tip | Raster before / after | Commit before / after | Settled before / after | Close before / after |
| --- | ---: | ---: | ---: | ---: |
| Screen pair | 1580 / 299 | 1643 / 394 | 1658 / 403 | 1128 / 1974 |
| Wet Mix | 1717 / 1534 | 1780 / 1595 | 1791 / 1608 | 1078 / 1215 |
| Lightpen | 1117 / 610 | 1179 / 664 | 1188 / 676 | 1446 / 1757 |

All 96 timed contacts per version ran on the ordered worker. Every
history fingerprint matched through undo and redo. Revised turnaround
including worker transfer averaged 350, 1556 and 625 ms respectively.
The subsequent tile apply took 0.35, 0.47 and 0.34 ms. Time to ink
completion improved more than time to close. The recording tail was
longer. Mean per-burst p95 pump gaps changed from 37 to 41, 35 to 36
and 36 to 35 ms. Peak sampled process RSS across this suite rose from
697 to 738 MiB. This includes the JIT, worker, test harness, recording
and history. No mobile memory or physical frame conclusion follows.

**Saturation.** Three deliberately starved 1536 × 1536 series each
sent 17 contacts of 512 points. All 51 completed in order with matching
Standard pixels, undo, redo and retry. Each deliberate 18th contact
hit the unchanged 8192-point guard once. The same host fixture before
and after took 4.53 to 2.64 s after lift on Lightpen, 5.81 to 5.38 s on
Wet Mix and 1.96 to 1.93 s on the 224 px oil pair. The revised editor
took 1.57 s to save and 9.41 s for the parallel recorder on disposal,
versus 1.83 and 8.00 s previously. The close wait is real and noisy.
These are single saturation runs and do not establish release latency,
battery use or the cause of any Android ANR.

A separate eight-contact Wet Mix profile counted 6,562,771 mask lookups,
35,753,493 candidate checks, 9,161,853 samples within the outer bounds
and no same-generation hits. A prototype culling candidates per 64 px
row segment matched the final hash. Median time to commit eight strokes
over four warmed trials per version changed from 1332 to 1325 ms, inside
the observed variation. It remains outside the app. A possible follow-up
is a native span kernel for visible secondary samples. Pass a bounded row of
typed data, retain the existing ordered accumulator, preserve division
and disable contraction. Require matching intermediate coverage as well
as final ARGB, and include both copies and synchronization in timing.
The separate [FFI microbenchmark](#brush-stress-tests) does not measure
a complete brush. No new native code ships.

### Feathered round paint on the ordered worker

Plain round wet paint has a uniform interior even when hardness is below
one. The worker intersects each scanline with the smaller of the hardness
ellipse and the fully antialiased interior. It leaves a pixel of margin
and uses the ordinary scalar path for the whole feather. The inner span
still visits each pre-stroke pixel in order for pigment pickup. Selection,
special blend modes, edges, gradation, texture and secondary masks are
excluded from this shortcut. No extra tile or pixel storage is needed.

Compare **Eight-stroke test → Loaded Round** without an installed Wet Mix.
On Linux x64 Flutter debug with the same seed, pressure and 768 × 512
document as 5eb219b, three processes per version each ran one cold and
seven warm eight-contact batches. Median / p95 / max warm times including
worker submission and finish fell from 465 / 630 / 654 to 266 / 407 / 430 ms.
Every contact matched the serial Standard digest. In three editor runs
per build at 1440 × 900, median last-lift debt fell from 995 to 679 ms.
The longest frame gap fell from 119 to 78 ms. Pooled input p95 was
27 versus 26 ms, but median whole-run p95 grew from 21 to 26 ms. These
are host measurements. An installed dual Wet Mix follows another path.

### Wet Hard Mix interiors on the ordered worker

For a fully covered wet dab, Hard Mix leaves the primary at one. The
ordered worker can process an interior run with a constant source-over
amount when all of these hold.

- Full hardness, ordinary unrestricted paint, no wet edge, gradation,
  burn, active coverage buffer, mirror, selection or special shape.
- A conservative ellipse interior with one extra pixel left on each
  side for the ordinary scalar sampler. No shape or grain resampling.
- Either no grain, or every nearest-neighbor Multiply texel clamps to
  one under this contact's actual contrast and bias. Check at most
  65,536 **texture bytes** once on the private brush. Larger or filtered
  sources use the regular sampler at their original precision.
- The secondary is within the bounded deferred prefix described below.

The worker visits the same 64 px mask blocks in FIFO order. It still
updates materialized coverage, samples each pre-stroke pigment in scan
order and deposits the original amount. Only equal consecutive destination
colors share a blend. Edges, later generations, partial grain and other
modes retain the general loop. A burst reuses at most 48 cleared mask
blocks, including alpha, generation and deferred bits. Their storage is
part of the existing 984 KiB allowance. No history or pigment passes to
the next contact through this scratch pool. Stopping the worker releases
it. Standard, Sliced and the document format are unchanged.

**Viewport under backlog.** A first contact already painted in part on
the UI isolate must finish before later contacts can run on the worker.
Once a second contact has lifted, the first can use the same conservative
Hard Mix interior proof between row deadlines. It keeps its original
cursor and pigment state. For image grain, the proof follows the immutable
mask bytes and current contrast and bias. A change invalidates the proof.
Single contacts keep the ordinary interactive path.

In the Linux debug editor, four warm trials per condition replayed eight
512 px synthetic dual wet contacts (248 events, 768 × 512 canvas) against
dd239db. All final pixels matched Standard and all runs committed eight
contacts with seven worker jobs. Medians below are Flutter host timings.

| Window | First lift to first commit ms | Last lift to last commit ms | Total ms | Texture submissions | Frame gap p95 ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1440 × 900 | 341 → 145 | 277 → 202 | 832 → 607 | 285 → 210 | 18.9 → 16.2 |
| 715 × 900 | 295 → 145 | 299 → 298 | 855 → 763 | 276 → 217 | 16.8 → 16.8 |

Worst sampled frame gaps were mixed (60 → 35 ms wide, 56 → 72 ms narrow).
The slowest narrow frame occurred after five commits. Worker raster time
remains a separate cost. These trials cannot establish device latency or
how often an installed brush meets the interior conditions.

**Paired host measurements against 795bc55.** The Flutter Linux debug
engine replayed the private imported Wet Mix at 512 px on a 1536-square
document. Identical document-space points, pressure, direction, speed,
tilt, alternating paths and fixed contact order. Two processes per version,
each with a cold eight-contact burst followed by three timed bursts at
each length. The harness submits completed contacts directly to OrderedInk,
including geometry planning, tile transfer and UI-side document commit.
A 4 ms timer samples event-loop gaps and process RSS during the burst,
before allocating readback buffers. No synthetic delay between contacts.
All final, undo and redo hashes match serial paint and the prior build.

| Workload | Median total ms | Worker raster ms | Longest warm timer gap ms | Median sampled peak MiB | Worst sampled peak MiB |
| --- | ---: | ---: | ---: | ---: | ---: |
| 8 × 12 points | 483 → 111 | 466 → 97 | 35 → 8 | 142 → 139 | 146 → 147 |
| 17 × 512 points | 1421 → 343 | 1383 → 291 | 44 → 22 | 134 → 132 | 138 → 155 |

For 17 contacts median tile application took 2.9 → 2.1 ms. The slowest
warm burst took 1606 → 431 ms. The worst cold 8-contact process high-water
mark rose from 302 to 334 MiB under JIT. Do not infer lower peak memory.
Isolating the run optimization from the block reuse showed the run
optimization accounts for most of the time saved. Reuse bounds allocation
churn. It does not guarantee a smaller resident set.

The separate importer and renderer regression used the private 41-tip
pack, seven independently imported tips and one native pair. All 49
two-color hashes matched 795bc55. Three additional 65,536 px cases
matched Standard as well. The 52 cases ran in Standard, forced row
interruptions and the ordered Viewport worker. All 104 ordered contacts
completed without fallback. Verify history after both colors whenever
both actions leave an undo record. No private inputs are shipped.

These timings exclude event dispatch, painting the widget tree, texture
uploads, project storage and replay encoding. They cannot be compared
directly to the earlier 3.87 s artificial saturation debt. The earlier RSS
sample also includes multiple full-document hash readbacks. Physical
display stalls, mobile release peak memory and battery remain open.
Keep the distinction between worker cost and end-to-end latency in
[the ordered regression suite](../test/ordered_ink_test.dart).

### Opaque Hard Mix visits

Independent Hard Mix returns one for a primary mask of exactly one, whatever
the secondary byte. The flow adjustment then adds zero. Pressure, edges, pickup and
deposition still run once in their usual order. Transparent and partially
covered primary pixels still need secondary coverage.

On the ordered worker and in interruptible pen work, keep the original
FIFO access for each pixel. Until the first read, its generation word can
instead hold a bit per visited secondary generation. Interruptible work
uses generation numbers 1 through 32 directly. The ordered worker assigns
bits to the first 32 distinct endpoints seen by primary impressions within
the first 96 secondary marks. A dense secondary can advance several times
between impressions. Retaining the original endpoints keeps those marks
available for a later rim read without a larger per-pixel buffer.
One tag bit per pixel distinguishes a visit set from a generation number.
Repeated visits at one generation share a bit. The prefix retains up to
32 mark references per contact on the UI isolate and 96 on the worker.
Tags cost at most 24 KiB across 48 blocks,
leaving total mask pixel storage at 984 KiB. Eviction clears the tags too.

An exposed rim, partial texture or visit past the prefix reads the bits from
oldest to newest. Each step uses the original 16-mark window, the original
maximum or accumulation rule, and **rounds to a byte before the next step**.
A materialized pixel returns to the normal journal. Marks and seeds advance
regardless of visibility. Neither the document nor the brush format changes.

An unrestricted prototype concentrated 22 ms of mask work on the 33rd
pass over a synthetic stationary 160 × 160 area on Linux x64. Standard
therefore keeps eager reads. Sliced work weights the deadline check by up
to 32 generations and can yield inside a smaller dab. A worker can resolve
a dense prefix without occupying the UI isolate. Reflected and selected
spans retain normal reads. A forced synchronous completion can still wait
for outstanding work. A row itself is indivisible.

### Ordered wet paint measurements

Wet image impressions with a fixed, nearest-sampled square power-of-two
grain at one texel per document pixel can use the image loop directly.
The worker wraps integer coordinates with a bit mask. The sampler still
divides the original byte by 255 before multiplying by shape coverage.
Transformed, interpolated and stamp-relative grains retain their prior paths.

Linux x64 Flutter debug runs compared 2679ed2 against this change in A/B/B/A
order. Each process timed one cold and six warm eight-contact sequences
per case, including worker submission and finish, excluding pixel hashing.
Across 12 warm sequences per version, median / maximum milliseconds were
874 / 967 to 159 / 171 for a dense wet dual import, 656 / 712 to 246 / 359
for Flat Bristle 512 and 495 / 653 to 439 / 471 for Ridged nib 2048.
All sequences matched the Standard digest after every contact. An unrelated
single textured stroke stayed near 96 ms. Process peak RSS reached 454 and
484 MiB respectively, including JIT, fixture loading and hashing.

The editor's Eight-stroke test at 715 and 1440 logical pixels wide reduced
the dual's last-lift debt from 2374 / 2264 to 847 / 916 ms. Peak frame gaps
remained variable, including a wide-window increase from 126 to 206 ms.
The imported recipe hash differed from the tablet report. These host runs
measure worker throughput and do not establish mobile latency or battery use.

[Regression coverage](../test/mask_path_test.dart) compares full ARGB with
Standard for sparse and dense crossings, seeded scattering, both accumulation
laws, multiple journal windows, FIFO reuse, exchange, undo and redo. The
[ordered tests](../test/ordered_ink_test.dart) also compare the worker
against serial paint. Run `./tipstroke test test/mask_path_test.dart test/ordered_ink_test.dart test/large_stamp_test.dart`.

**Measurements against c9ab5ee.** A trace from a 512 px imported wet
dual recorded 841,965 visits, with only 82 below full primary coverage.
An isolated Dart AOT replay of the captured mask geometry took 40.3 → 6.0 ms
median and 49.7 → 10.7 ms p95 in alternating order, 30 timed passes per
version. The same replay for the 65,536 px Multiply control took 38.4 →
35.9 ms median. Separately, 3,120,000 generated Hard Mix outputs across
100 seeds matched byte for byte, including delayed reads beyond the prefix.
These measure the mask only. The host had no working release Flutter display.

The full Flutter debug runs used the existing device-comparison inputs
in Sliced with a non-expiring deadline, so the clock included all drawing
and no scheduled pauses. Each process performed a Standard reference,
seven warmups and 13 timed passes. Two processes per version ran in
old/new/new/old order. Wet Mix 512 wall median fell from 127 to 54 ms,
p95 from 193 to 105 ms and peak from 208 to 174 ms. Median Linux thread
CPU time fell from 127 to 52 ms. All 11 ARGB hashes matched. The separate
two-color comparison with forced row interruptions also matched across
the 41 private imports, seven independent imports and a native screen pair.

This is specific to eligible Hard Mix coverage. Control wall medians
in ms varied in both directions on the shared host. The native screen
pair changed from 17.8 to 17.2, Wheatgrass 109 to 102, Paper Daisy 32.8 to
33.0, Lightpen 96.7 to 102.8 and a 65,536 px dual from 89 to 94. The
latter's p95 changed from 122 to 126 ms and its worst from 122 to 207.
These controls do not enter the new path. No general speedup is inferred.

Eight overlapping Wet Mix contacts at 512 px went through DrawingPage
with 104 stylus events, changing pressure and tilt, a rotated 768 × 512
document, a serial reference, a warmup and three timed Viewport bursts per
layout. Each burst verifies the final pixels and all eight undo and redo
states. The split layout ran old then new and the full layout ran new
then old. Entries are medians in ms. The last two columns give the median
of each trial's p95 pump gap and the worst single gap, respectively.

| Logical surface | Worker raster | First down to commit | Last lift to commit | Gap p95 | Max gap |
| --- | ---: | ---: | ---: | ---: | ---: |
| 713.5 × 900 | 2134 → 780 | 2389 → 888 | 2331 → 873 | 87 → 53 | 182 → 115 |
| 1440 × 900 | 1734 → 663 | 1987 → 865 | 1949 → 857 | 61 → 68 | 183 → 104 |

All 96 timed contacts finished on the worker without fallback or a
capacity hit. All 20 serial, warmup and measured sequences agreed on the
complete history digest. No worker was busy after disposal. Median tile
application stayed below 1 ms. Peak sampled process RSS
changed from 494 to 476 MiB and 470 to 487 MiB. Closing **after** those
history operations waited on concurrent saves and recording. Median close
grew from 1399 to 1843 ms and from 1462 to 2142 ms. A shorter render can
leave more recording pending. These runs do not isolate the cause.

In one 1536 × 1536 saturation run per version, 17 contacts of 512 points
each reached the ordered worker with zero fallbacks. The unchanged queue
held 8192 pending points. A deliberate 18th contact hit the guard exactly
once. Finishing, undoing, redoing and retrying matched Standard and the
previous build. Worker paint took 5.98 → 2.94 s. Time from last lift to
commit took 7.00 → 3.87 s, and the entire simulated input and drain took
26.13 → 25.07 s. The p95 pump gap fell from 72 to 64 ms, but the worst
rose from 286 to 328 ms, process RSS at the sample rose from 302 to 455 MiB,
and recorder drain on exit took 2.49 → 4.01 s. This is one shared-host
debug run per build. Treat it as evidence of remaining backlog and
variability. Physical display latency, battery and Xiaomi release behavior
remain unmeasured. Next separate recorder compression, durable file writes
and worker contention in a sustained profile before changing storage.

### Exact image stamps and blending

The shared full-resolution image loop now handles a linear Add or Screen
contact and maximum coverage as well as ordinary pigment. It reads the
original tile for each contact. On previously painted pixels the light
accumulator still belongs to this stroke alone. A maximum-coverage stamp
updates its byte mask before blending against the original pigment.
Selections, linked colors, reference layers, unsupported edges and other
blends still follow the general loop.

For a rotated image the two source axes constrain the horizontal span
on each scanline. Leave a pixel of margin and still evaluate the original
transform, rim, grain and bilinear filter. Near-axis angles and small
rows use the original bounds. The color loop keeps binary64 order and
channel division unless the divisor is exactly one. Multiplying by a
reciprocal can change the byte at a half-way boundary.

[Sampling checks](../test/grain_columns_test.dart) compare forced pauses
against the full-selection scalar path including cross-color overlaps,
linear light, glaze, wet paint and replay. [Blend tests](../test/stamp_blending_test.dart)
exercise transparent, partially covered and opaque pigments.

### Ordered Viewport ink

A fast second gesture can arrive before the first impression has run.
The [exact worker](../lib/ordered_ink.dart) can take that complete contact
or a lifted follower. It processes one contact at a time, in order. The
existing Viewport preview is separate. Neither the preview nor queued
traces enter the document. Standard stays the default.

- The original UI transaction remains open, with its seed, initial
  input, editable stroke, undo state and untouched FIFO. Only a pristine
  contact on ordinary unrestricted top-layer paint qualifies. The worker
  runs a geometry pass with the actual stamp code. Clipped bounds include
  scatter, pressure, rotation and tilt. It asks only for those sparse tile
  keys and treats any unplanned read or write as a failed job.
- Send changed preimages four tiles per message, yielding to the event
  queue between groups. A matching tile identity allows reuse from the
  immediately preceding result. Transfer mixed-paint coverage explicitly.
  The worker runs the real full-resolution brush in its original order.
  For a full-strength independent Multiply or Darken mask, an area outside
  every secondary impression can be excluded when all possible mask
  blocks fit without eviction. Larger sets keep the original traversal.
- Stage the returned deltas off the live layer. Check the layer, frame,
  revision, undo token, brush, contact and original tile identities.
  Publish the complete delta synchronously, using the original tile
  objects for undo. Record the original pressure, speed, tilt and bearing
  and run normal finish, history, recording and save. A no-op still
  completes without adding an undo step. Cancel and teardown invalidate
  the port and discard staged work.
- Eligibility starts at 96 document pixels and requires a multi-sample
  gesture with at most 1024 pending points and 2 MiB of mask samples.
  A 96-tile lease limits each ARGB set to 6 MiB. Preimages, replacements,
  queued messages, coverage data and the two isolate heaps cost additional
  memory. Large jobs, pressed memory, cold encoded cels, unsupported edits,
  missing leases, timeout or worker errors use the original cooperative
  renderer. A partially rendered stroke continues at its current cursor.
  On-time spare slices can also run with queued lifted followers. Active
  input still cancels the extra turn. These are scheduling limits only.
- The old warning also covered desk contacts, additional pen buttons
  and incompatible tools. A full queue and a conflicting action now have
  separate counters and messages. Crossing from the desk retains the
  exterior approach. Pending feedback and the last submitted picture
  respect the page and selection. The separate desk guide is suppressed
  during pending Viewport work. A queued color trace uses one translucent
  fill across contacts, narrowing broad feedback while the queue drains.

Run `./tipstroke test --no-pub test/ordered_ink_test.dart test/ink_admission_test.dart test/ink_sustained_test.dart test/ink_device_test.dart`.
One widget test deliberately sends 129 taps before pumping. The 130th
contact alone reports full. Pan still works. The device comparison uses
an eight-contact wet dual probe at 96 px on Standard and Viewport, plus
the original two-stroke comparison. The nested `sustained` entry records
accepted contacts, queue peaks, actual capacity refusals, commit count,
undo steps, pan, input and pixel differences. `orderedWorker` separates
planning, worker raster, tile counts, UI application and turnaround
including dispatch and transfer. Turnaround excludes normal finish and
display. `engineUs` continues to time synchronous UI Sketch calls only.

Two private host debug runs per version used five successive stylus
gestures at 512 px, except the 65536 px oil pair. A 384 × 240 rotated
editor included replay recording, undo, autosave scheduling and tile
submission. Pumps targeted 16.67 ms. Values below are means in ms.
Drain runs from the final lift through the first dry pump. Total runs
from first down through the subsequent settled tile pump. It excludes
waiting for disk writes. Every intermediate undo and redo pixel hash
agreed with 06c7302. The weave proxy is the native hatching and dots
pair used below. No device preset identity is inferred.

| Case | Previous drain | Ordered drain | Previous total | Ordered total |
| --- | ---: | ---: | ---: | ---: |
| Weave proxy | 1572 | 1619 | 1758 | 1839 |
| Oil pair | 714 | 367 | 896 | 538 |
| Lightpen | 1893 | 1539 | 2066 | 1693 |
| Wheatgrass | 854 | 947 | 1029 | 1098 |
| Paper Daisy | 848 | 656 | 1011 | 802 |
| Wet Mix | 1545 | 1067 | 1768 | 1208 |

The six total times summed to 8.53 s before and 7.18 s after.
The weave proxy and Wheatgrass regressed. Worker raster alone took
1432 ms of Lightpen's 1494 ms worker turnaround. The UI tile swap and
gesture capture cost 0.6 ms in total there. Peak sampled process RSS
was 403 and 408 MiB. Debug pump gaps remain noisy and often worse.
Mean per-run p95 fell from 74 to 52 ms on Lightpen but rose from 37
to 78 ms on Paper Daisy. Isolate startup, JIT and recorder work are
included. These results do not establish Android frame pacing, display
latency or the cause of any ANR. Profile worker raster and input under
sustained device load before choosing any new default.

The larger follow-up used a 1536 × 1536 editor, the same five gestures
translated near the center, and all tips at 512 px. We ran the previous
version, the worker twice, and the previous version again. We checked
every tile at every history position, including redo. All hashes matched.
All 60 eligible contacts completed on the worker. Across both worker
runs, 1248 tile versions were reused, 10 sent to the worker and 1314
changed tiles returned. The app still renders and uploads every result.

| Case | Previous drain | Ordered drain | Previous total | Ordered total |
| --- | ---: | ---: | ---: | ---: |
| Weave proxy | 4246 | 2731 | 4485 | 2910 |
| Flat Bristle | 1032 | 618 | 1217 | 790 |
| Lightpen | 2090 | 1838 | 2257 | 1982 |
| Wheatgrass | 1671 | 1334 | 1845 | 1477 |
| Paper Daisy | 2199 | 1410 | 2376 | 1561 |
| Wet Mix | 2957 | 1800 | 3118 | 1939 |

The mean sum fell from 15.30 to 10.66 s. Peak sampled RSS increased
from 471 to 487 MiB. Mean p95 pump gaps increased for five cases, for
example from 33 to 51 ms on Paper Daisy, and fell on Lightpen from
72 to 66 ms. Raster time still accounts for 1756 of the 1768 ms
worker turnaround on Wet Mix. Frame pacing and time spent waiting for
the final result are separate constraints.

### Android input watchdog

Android CI runs [the watchdog](../android/app/src/androidTest/java/dev/tipstroke/app/StrokeWatchdogTest.java)
on a disposable API 35 emulator after verifying Downloads. It enters the
actual Flutter editor, selects Viewport, dispatches eight rapid stylus
contacts using a 512 px Flat Bristle preset on a 1536 × 1536 canvas,
pinches, checks Undo availability and reopens the menu. A 50 ms
main-Looper heartbeat, system ANR events and input dispatcher diagnostics
complement the Dart counters. This is a liveness check. It does not
measure physical presentation or assert the exact number of strokes in
the saved drawing. Run locally only with a fresh disposable emulator
and the CI attachment fixture via
`CI=true TIPSTROKE_INPUT_WATCHDOG=1 bash tools/check-project-attachment.sh`.

### Compare worker timing

In development builds, choose **Canvas actions → Brush rendering →
Compare worker timing**. This opt-in comparison uses the eight-stroke
wet case below and labels the Loaded Round fallback when no installed
Wet Mix qualifies. It runs Standard for reference, then previous Viewport,
Early worker, Early worker and previous Viewport. Only the comparison
retains the old Viewport scheduler as a control. The Early worker rows
use the current drawing policy. The JSON mode names remain unchanged.

With Viewport selected, the preview starts immediately. For an intact
ordered-worker contact at least 96 px across with an active preview, the
scheduler prepares the isolate on the second held frame turn. Lift within
eight turns can send the entire gesture, including the first contact,
to the ordered worker. A longer gesture, missing preview, memory pressure
or unsupported operation uses the local cursor. Recheck eligibility at
submission and validate the original layer and history before applying
tiles. A partly rendered stroke never restarts. Standard remains the default.

The phase JSON carries `comparison: early-worker-abba-v1`, pair and
trial indices, the brush fallback flag, actual worker completions and
p99 frame gaps. Check both pairs and any fallbacks before comparing.
A one-step undo and redo check runs after the final timed readback.
The report includes tile hashes for these states, no source image data.
Open **Latest report** to save or share the JSON. One run is a paired
sample, insufficient to establish a stable latency distribution.

### Temporary mask comparison

In Development open **Canvas actions → Brush rendering → Compare mask
processing** once. Keep the window unchanged until the report opens.
Use **Save JSON to Downloads** or **Share JSON**. The last result is
also available from **Latest report**. No hand-drawn reference is needed.

Standard establishes pixels and history on a scratch canvas. The same
eight contacts then alternate between current Viewport (A) and Shared
mask (B) in AB, BA, BA, AB order. Both use the same scheduler. No mode
is installed, persisted or selected in the editor. The report identifies
a compatible installed Wet Mix or an original synthetic wet dual fallback.
Compare only matching recipes and device conditions. A verified result
means the runs matched, with all eight worker jobs per Viewport trial
and nonzero candidate work. It makes no speed claim.

Only the benchmark sets the worker request flag, requiring both a scratch
timeline and a trial callback. B records one visit for 32 adjacent positions
only if all are already deferred in the same mask block. A position resolved
from the shared visit mask has a positive generation and cannot rejoin
until block reset. The worker resolves the union of shared and individual
visit bits in the existing order. Scratch overhead is at most 512 bytes of
typed data per active block (48 blocks). Each row reports the number of
groups processed by each candidate job in `maskBatches`.

Use `peakGapOverlap` for elapsed intersections with the longest sampled
Flutter callback gap. A gap can overlap concurrent worker rasterization,
UI paint and nested image readiness. Never sum these spans or infer GC,
thread starvation or physical presentation from unattributed time.
Consult the raw per-frame timings and interval rows below for context.
An inconclusive result or an early thermal stop cannot establish a win.

### Optional eight-stroke timeline

In a Development build choose **Canvas actions → Brush rendering → Eight
strokes + timeline**. Leave the app in the foreground and keep the same
window size. Choose **Save JSON to Downloads** on Android or **Share JSON**.
The saved report can also be opened under **Latest report**. No manual
strokes, system trace or developer options are required for the JSON.

Only this action adds timelineVersion 1. Each row starts its own monotonic
trial clock at zero just before input. Add `phases.timeline.originUs` to
row times to align with the Dart VM monotonic clock across isolates. The
four warm-up gaps use a separate pretrial clock. Each named `spansUs`
array contains alternating start times and durations in microseconds.
Read input in order, 30 samples per contact, with lifts in a separate array.
`commitsUs` gives actual editor commit times. The first visible sample is
a post-frame readback with changed pixels. Match `frameBuildRasterUs`
triples to `phases.frames` by the first column (trial frame number). Only
Flutter timings matched by engine frame ID are retained. A missing sample
is unknown. No display presentation, GC or GPU upload completion is inferred.

The worker table logs completed ordered jobs only. Queued means admission
to the ordered worker after lift. Plan start is receipt in the isolate.
Raster starts after source tiles arrive. Packet sends may overlap receipt.
Apply covers the final tile swap and journal preparation before editor
finish. Image spans run from request to an available image handle. Snapshot
spans include asynchronous readback and can outlast settlement. Nested spans
overlap. Limits per row are 2048 spans, 8 jobs and 512 linked timings.
Check omitted counts before interpreting gaps. No stroke coordinates, image
data or system trace are included in the timeline.

For optional local Android correlation on a dedicated test device, use
Developer options → System Tracing only if the device supports tracing
this app. Keep unrelated apps closed and avoid private content. Start the
trace immediately before the benchmark and stop immediately afterwards.
Inspect locally in Perfetto. If app tracing was enabled on Android 10+,
look for `TipStroke/inkTraceStart` and `TipStroke/inkTraceEnd`. Each
corresponding `markerWindowsUs` pair brackets the platform call in Dart
monotonic time. Use the bracket for approximate alignment, allowing for
scheduling delay. If labels are absent, use the JSON alone. System traces
can contain unrelated OS activity and should remain private. TipStroke
does not start a system recording or request tracing permissions.

### Eight-stroke phase report

Development builds offer **Canvas actions → Brush rendering → Eight-stroke
test**. Keep the app in the foreground. Each run compares Standard and
Viewport in order, without changing the drawing, chosen mode or gallery.
Open Latest report to copy the summary or save/share the same version 1
JSON through the verified report writer. The new suite key is `phases`.
Quick and Stress keep their earlier paths.

Each scratch paper is 768 × 512 at 1× fit. The test uses Flat Bristle
512 px, a local wet-paint preset containing “Wet Mix” at 512 px or the
native Loaded Round fallback, and Ridged nib at 2048 px. These are test
selections only. Eight strokes send 248 stylus events with 16 ms source
timestamps, five position samples per Flutter frame and a lift after
every 30th position. Physical injection is separate. Compare the recipe
digest, actual seed, input hash, pressure, window and scale within an
experiment. Check the final tile digest, pixel differences, undo count,
rejected contacts and completion before attributing performance.
The report uses a public test label for the installed preset. No private
pixels, sample coordinates, source paths or gallery identifiers are saved
by this suite.

The four idle intervals use a separate pre-input clock. Trial microseconds
start at the first dispatch. The outer lift field refers to the last lift.
Pair each `phases.liftsUs` with the corresponding `commitsUs` for
individual waits. Per-phase gaps are assigned by the activity at the
start of an interval. The frame containing final lift counts as input.
Use the slowest frame's cumulative counts alongside the previous row to
locate work. The first 512 frames and the worst frame survive in detail.
Each cost retains the first 2048 durations for p95 plus a full-run count,
sum, maximum and time of maximum. Totals overlap. Paint includes composite
and image requests. An async image-ready interval includes scheduling.
Image readiness and the first following paint both precede actual display.
Worker turnaround includes isolate startup and waits. Packet timings only
measure the synchronous Dart send and receipt. Never subtract them to
claim a pure memory-copy duration. Project saves, recording and artwork
export are inactive on the scratch surface. Separate timeline spans cover
report saving and export, including any time in a destination picker.

The Android watchdog separately reports idle, stylus injection, pinch,
menu navigation, wait for the picker result and picker closure. A 50 ms
Looper interval overlapping two phases is shown in both, in full. A -1
peak means no measured interval. The trailing incomplete interval is
reported separately. Android may coalesce the 248 requested events.
The last completed gesture's move count is not a total. Do not compare
the 1536-square debug watchdog directly with the in-app release fixture.

#### Inspecting the renderer while ink settles

On Android CI [046e4cad](https://github.com/khonager/TipStroke/actions/runs/51919000848)
the 478 ms main Looper gap started during the pinch and ended before
the Canvas actions tap. The 6037 ms result-wait phase includes polling
and scrolling. It cannot be attributed entirely to painting or layout.
The development picker previously waited for every pending Viewport stroke
before it could open. A command waiting this way also refused later contacts.
The picker now observes a lifted batch without closing pen admission.
It shows descriptions immediately. Results, comparisons, tests and mode
changes become available only after the batch commits. Closing the panel
abandons its listener without scheduling an action. Other commands keep
their normal ordering. [The test](../test/ink_admission_test.dart) closes
the pending panel, queues a second contact and reopens it before completion.

The same Android poll logs the first observed panel, whether it was waiting
and the committed result time. A value of -1 means no panel marker was seen.
Polling starts after the action transition and samples every 250 ms, so it
can only bound accessibility readiness. In debug builds after opening Brush
rendering, `InkWatch zoom` counts camera updates for a paint and distinguishes
uploads of current tiles at a new resolution from dirty or uncached tiles.
`beforeTilesUs` starts at the first camera update, `tilePaintUs` spans
the CPU tile pass and `frameCallbackUs` includes intervening callbacks.
`InkWatch commit` separates synchronous document finish from notifying
the editor, including scheduling the recording and save. Worker time,
asynchronous disk and GPU completion, input delivery before the camera
update and physical presentation are outside those intervals. Read the
logs alongside the watchdog timestamps before attributing any pause.

#### Viewport zoom during a backlog

The [debug run on 65f3764](https://github.com/khonager/TipStroke/actions/runs/51921842575)
sampled the panel while strokes were pending, 5123 ms before it sampled
the completed result. One camera paint replaced 31 current textures, all
due to a scale change. The tile pass took 330 ms out of 698 ms from the
first Flutter camera change to the frame callback. Another 319 ms elapsed
before the tile pass. The longest of eight synchronous finish calls took
8.5 ms and the longest editor notification took 26.9 ms. The 555 ms
Looper gap began just before the pinch. Android coalesced the last
contact differently from the previous run. Neither peak is a release
device measurement.

While Viewport finishes ink, a scale change now uses the existing quick-fit
budget for replacing current cached textures. It updates up to four of those
textures per paper paint. The camera transform still takes effect on the
first paint. Until each replacement is ready, the canvas shows the same
content at its previous display resolution. Missing and edited tiles bypass
that budget. Each paint targets the latest scale, even if the gesture
reverses. The [navigation test](../test/ink_navigation_test.dart) checks
the first batch, all final display sizes, the underlying pixels and undo.
No change to the stamp raster, selection, export or Standard mode.

For an optional local Perfetto capture, use an otherwise empty disposable
API 35 emulator with just the debug test APK and target installed. In a
second terminal while the instrumentation starts, run the following
short app trace. It needs neither root nor a screen recorder.

```sh
adb shell perfetto -t 40s -b 8192 -o /data/local/tmp/tipstroke.pftrace -a dev.tipstroke.app.debug view
adb pull /data/local/tmp/tipstroke.pftrace
```

Keep the trace local. Inspect the `StrokeWatchdog/` sections on the
injector and the `looperGapMs` counter on the main thread. The separate
in-app run exposes `TipStroke/` labels for input, lift, engine, finish,
composite, paperPaint, reportSave and reportExport in a Dart timeline
when tracing is available. Use a trace-enabled debug or profile build.
Neither run turns on recording for the user. No automatic trace upload.

### Exact stamp throughput

In the Android 220403425 stress report the 23 Viewport runs had a median
31.7 ms lift to commit. The slowest installed 512 px case took 1827.4 ms.
The same case took 1978.7 ms overall with 1082.7 ms inside synchronous
engine calls. Standard took 513.1 ms overall with 401.1 ms in the engine.
The quick report's 0.8 ms median hid a 596.2 ms wet dual burst.

The earlier scheduler allowed one 8 ms turn per 60 Hz frame after lift.
That accounts for considerable waiting. It does not explain all the extra
time spent inside the engine. The stopwatch includes OS preemption and GC,
and excludes waiting between calls. Nested resumes only count once. A
preview drawn on many frames can reuse the same worker result.

To separate resumption from frame pacing, a private host probe replayed
the stress path on 384 × 256 papers at 512 px and immediately resumed
suspended work. Values are ms, averaging two medians of five timed passes
after warmup with rotating order. The weave proxy uses native Manga
hatching and Manga dots 50% with an independent Darken mask. The device
recipe and source matches were not verified.

| Brush | Old unsliced | Old 1 ms | Old 8 ms | Revised 8 ms |
| --- | ---: | ---: | ---: | ---: |
| Weave proxy | 143.1 | 144.3 | 143.8 | 120.5 |
| Lightpen | 221.3 | 210.7 | 213.6 | 185.7 |
| Paper Daisy | 83.7 | 85.0 | 84.9 | 70.9 |
| Wet Mix | 150.1 | 157.1 | 157.7 | 148.5 |
| Wheatgrass | 74.4 | 76.4 | 73.6 | 79.7 |
| Oil and ridged nib | 55.9 | 56.1 | 56.5 | 58.7 |

Immediate resumption alone did not reproduce a 2.7× increase. Two cases
were slower. Oil has no primary image grain. The mobile scheduler, cache
pressure, texture work and concurrent worker remain open questions.

The general blend loop now reuses the existing bounded 4096-column grain
index and fraction arrays (64 KiB) for eligible unrotated or canvas
grain. A scalar key avoids rebuilding identical columns on resume. Wider
spans, rotated local grain and selections retain the scalar path. Full
strength Darken can advance an independent mask first and avoid primary
lookups on zero coverage. No change to pressure, order, resolution,
spacing or serialization. [Forced resumes](../test/grain_columns_test.dart)
compare to scalar sampling through editing, undo and redo.

### Bounded time after lift

Only Viewport can use one extra event-loop turn per frame after lift. It
requires two timely frame starts, no following pen, no intervening pointer
down or move and at least 1 ms of unused time inside the first three
quarters of the nominal interval. Timing begins before build and paint.
The extra budget is at most 4 ms at 60 Hz or about 2 ms at 120 Hz. The
engine still checks deadlines between row blocks or small impressions,
so actual work may overrun. A new contact, navigation or clearing the
stroke cancels a pending extra turn. Standard keeps its scheduling.

Quick and Stress report p95 and worst completed lift time. Each row counts
resume calls, paper paints, extra turns with total and peak time, tile
submissions, byte volume and elapsed time converting pixels and requesting
decodes. Asynchronous uploads and GPU completion are outside that window.

A private widget test entered Stress from Brush rendering four times in
old, revised, revised, old order. All 184 inputs and final tile hashes
matched across all four passes. All 32 follow-up probes passed. Mean
post-lift times in ms over two runs per build were as follows.

| Viewport selected | Earlier | Revised |
| --- | ---: | ---: |
| Weave proxy 512 | 133.7 | 83.7 |
| Lightpen 512 | 167.8 | 136.3 |
| Wet Mix 512 | 176.0 | 138.5 |
| Paper Daisy 512 | 51.2 | 53.8 |
| Wheatgrass 512 | 29.4 | 38.5 |
| Oil and ridged nib 65536 | 145.6 | 169.4 |

The accelerated debug test pumps often completed before the worker
published a preview (19–21 fallbacks per 23). These measurements cover
the selected scheduling path and exact commit. They cannot predict
physical frame timing or the cost of sustained native preview on Android.
Use the slowest completed cases and follow-up handlers alongside medians.

### Exact worker feasibility

Run `./tipstroke test --no-pub --dart-define=TIPSTROKE_WORKER_PROBE=true test/ink_worker_probe_test.dart`.
A test-only persistent isolate consumes one 128 or 256 KiB strip at a
time, calling the same sampler over mixed-alpha input. The probe checks
every pixel of one axis-aligned dry, local-grain impression on a 1024 × 768
surface. Medians in ms across three host debug runs with two warmups
and seven timed passes per size include dispatch, transfer and merge.

| Diameter | Inline | 128 KiB | 256 KiB |
| --- | ---: | ---: | ---: |
| 96 | 0.768 | 1.156 | 1.052 |
| 512 | 14.018 | 17.867 | 16.619 |
| 1024 | 45.216 | 49.381 | 53.580 |
| 65536 | 60.812 | 59.750 | 57.215 |

The largest 256 KiB case took 12 round trips and 3 MiB each way. Median
host send and merge work was 0.925 ms, with a 0.260 ms longest synchronous
burst. Launch cost another 6.1–12 ms. Total time beat inline in one of
three runs at this size. Smaller impressions paid for extra transfers.
This is a scheduling proof only. The editor still uses the UI isolate
for exact ordered work. Independent strip dispatch would restart wet
reservoirs, secondary histories, random sequences and grain phase.
A safe next experiment would lease immutable sparse input tiles, keep
the entire ordered stroke state in one worker and return bounded dirty
batches tagged with layer, frame, contact and revision. Reject obsolete
responses and publish undo and editable history once after completion.
Measure worst drain and handler cost including real uploads and saves
before replacing the current path.

### Row cache

The [Row cache](../lib/shape_rows.dart) experiment accelerates **final**
paint on eligible dry stamps. The selector and copied report show
**Row cache used** if any impression took the path and **Sliced fallback**
otherwise. Smooth, axis-aligned image shapes with separable grain can
reuse two horizontally interpolated source rows. The sampler preserves
the original multiply and addition order, edge clamping, reflection and
per-pixel source-over blending. Only the existing unrestricted dry image
path with 32–4096 clipped columns and at least 12 rows can enter it.
A wider impression keeps the original limits and full detail via Sliced.
Wet paint, independent masks, Add, rotation, clipping and unsupported
grain also keep their usual ordered path. Temporary arrays grow to at
most 160 KiB per sketch. A new impression or resumed slice invalidates
both source rows.

Run `./tipstroke test --no-pub --dart-define=TIPSTROKE_ROW_BENCH=true test/shape_rows_test.dart test/shape_speed_test.dart --concurrency=1`.
[Checks](../test/shape_rows_test.dart) include native editor gestures,
edge clamps, forced splits, cancellation, undo, redo, editable replay
and fallback pixels. [Timing](../test/shape_speed_test.dart) alternates
Sliced and Row cache over the same pressure sequence on a 640 × 432
document, with two warmups and seven measured samples per variant.
Three debug runs using 61 and 509 pixel wide synthetic sources gave these
ranges for reductions in median CPU stroke time including finish.

| Diameter | Reduction |
| --- | ---: |
| 96 | 10.5–18.7% |
| 512 | 17.5–29.7% |
| 1024 | 18.5–27.5% |
| 4096 | 20.7–35.8% |
| 65536 | 22.6–33.4% |

The 16 px fallback varied from 14.8% slower to 12.3% faster. These
measurements exclude screen presentation. Verify sustained speed,
energy and frame pacing in release builds before considering wider use.

### Magnified dry stamps on the ordered worker

Viewport can also use the two-row sampler on complete leased contacts.
This requires the existing dry image conditions, at least 128 × 64
clipped pixels and at least two destination rows per source row.
Interrupted UI work retains its original path so a deadline does not
repeat column setup. Standard remains the reference. A worker can use
up to 160 KiB of row arrays per sketch plus 2 KiB for nearest Multiply.
For that grain the worker evaluates contrast and bias for each possible
byte once per impression, preserving the order of depth and shape math.
Smooth or other blend modes still sample their original grain directly.

Run `./tipstroke test --no-pub test/viewport_rows_test.dart test/ink_device_test.dart --concurrency=1`.
The editor path is **Canvas actions → Brush rendering → Eight-stroke test**.
Use the procedural large-texture case (768 × 512, 2048 px, eight contacts,
248 events). Compare final debt, contact count, exact pixels, frame gaps
and worker count together. Worker count depends on when input arrives.

Linux x64 Flutter 3.47 debug, compared with f96d07d, alternating versions:

| Milliseconds | Before | Worker rows |
| --- | ---: | ---: |
| Eight forced worker contacts, median / p95 / max | 527 / 695 / 764 | 292 / 491 / 498 |
| Individual raster, median / p95 / max | 62 / 98 / 224 | 33 / 66 / 194 |
| Editor last-lift debt, median / max | 536 / 757 | 249 / 362 |
| Editor time to last commit, median | 1333 | 1183 |

Direct tests excluded hashing and used three fresh processes per build,
one cold and seven warm batches each. All per-contact ARGB digests matched
Standard. The editor ran six times per build at 1440 × 900 logical pixels.
Pooled p95 of the 47 pre-lift frame gaps per run stayed near 65 ms. The
median of whole-run p95s rose from 31 to 43 ms with fewer drain frames,
the longest gap rose from 145 to 183 ms, and median process peak RSS rose
from 551 to 598 MiB (maximum 613 to 611 MiB). These debug timings establish
less raster work. Device frame pacing and energy remain unverified.

### Automated device comparison

In a development build open **Canvas actions (…) → Brush rendering → Run quick test**.
The comparison starts immediately. Keep the app foregrounded. **Stress test**
adds longer sweeps and more local examples. **Latest report** reopens the
last local result. The normal editor mode, selected tip, artwork and undo
stack are unchanged. No gallery project or recording is created. The existing
**Compare last stroke** still serves a different purpose. It checks the
actual samples the editor received from a particular pen.

On the Xiaomi 23043RP34G, Android 14 release 0.1.3-dev.220401785,
the earlier stress report completed all 184 trials with matching final
pixels and input, no blank results and no timeouts. Each row covers 23
cases. Times are ms. This report predates the interaction probe.

| Mode | Median first sampled change | p95 gap | Median lift to commit | Fallbacks |
| --- | ---: | ---: | ---: | ---: |
| Standard | 24.2 | 53.8 | 0.4 | 0 |
| Sliced | 15.8 | 25.7 | 79.1 | 0 |
| Row cache | 14.6 | 27.4 | 45.9 | 19 |
| Live preview | 10.8 | 24.2 | 82.0 | 0 |
| Visible first | 13.0 | 25.7 | 27.1 | 16 |
| Shape preview | 10.8 | 24.5 | 89.1 | 0 |
| Frame first | 8.8 | 25.6 | 112.2 | 0 |
| Viewport | 9.4 | 24.9 | 65.7 | 3 |

The [suite](../lib/ink_cases.dart) runs 6–8 short or 12–23 extended cases
through all eight modes. Each case starts with Standard as the pixel
reference. Other modes rotate their starting order across cases. A clean
[editor paper](../lib/ink_device.dart) receives synthetic down, move and up
events via the same Flutter stylus handlers. Input times are fixed at
120 Hz with two points per frame or one nine-point burst. The packet
schedule does not model OS coalescing. The point stream includes pressure,
tilt, orientation and changing speed. Brushes are local copies. Recognized
installed names select examples only and never alter their rendering.
The active stamp, custom wet and dual examples can also be selected.
There is no source download.

The normal scratch document is 384 × 256. A 65536 px wet dual burst
on 896 × 640 at 1.6× and 0.27 radians lets the worker race final ink
under heavier load. The angle is in radians in the report. We use smaller
scratch papers to bound reference storage and readback. Peak memory is a
sample of process RSS including the app and test harness. Budgets are
1.8 s per quick trial and 45 s per quick run, or 3.6 s and 180 s for
stress. The eight-contact check alone can use four pair intervals (7.2
or 14.4 s total). The first commit and every subsequent commit still
have to arrive within a trial interval. Further frames, preview updates
and queued samples do not extend this deadline. The report separates
`sustainedTimeouts` from single-trial timeouts. Interrupted probes keep
their individual commit times and omit a completed lift duration.
Checks are cooperative. A synchronous Standard stamp, platform
call or report write can overrun the budget. Moderate heat or a timeout
adds a pause. Severe heat where reported, a window change, backgrounding,
memory pressure or Cancel stops testing. The suite takes no wake lock.
A single local JSON checkpoint is replaced after each case and on a
controlled stop with completed trials. A sudden process kill can lose the
current case. The export path verifies bytes locally before opening a
provider or share sheet. On Android **Save JSON to Downloads** stages one new private MediaStore
entry in Downloads/TipStroke. It syncs the regular file, verifies the
contents before publication, then reopens it twice with a delay and checks
the indexed size. The receipt includes the actual filename and verified
length. **Save as…** uses the system picker with the same two post-close
checks, including reported size when available. A provider can change its
content later. Check the destination before retrying a failed export.
The local report remains available. Share intentionally includes brush names and rendered synthetic
samples. It excludes original masks, project pixels and actual pen history.

Read **First** and **Lift** as medians across completed trials and **Gap**
as the pooled 95th percentile of sampled gaps. A fallback is a trial where
the requested specialized path was not observed. The exact paint may have
won the race. Inspect each brush before comparing costs. A single pass,
cold starts, heat, frame timestamps and readback overhead can affect rank.

- The [metrics](../lib/ink_metrics.dart) include handler durations, queue
  peak, time in synchronous paint calls, lift, commit, drain, and tile
  upload settlement. Frame gaps start at contact and continue between
  post-frame callbacks. Flutter build and raster statistics only use
  matching frame IDs. Late or missing reports can leave partial coverage.
- **First** samples a change over three byte levels in any channel of a
  96-pixel-wide test-paper readback. This can include a guide. Its time
  is the post-frame callback for that picture. Physical scanout, touch
  delivery latency, battery usage and GPU execution remain unmeasured.
  At most two probes are outstanding and 18 timed probes are requested.
  The report records misses, blank samples after ink, worker grid, updates,
  painted frames, handoff, and selected PNG pairs. Interim differences may
  include an incomplete input stream. They cannot establish final fidelity.
- Compare the accepted order and dynamics hash, recipe hash, seed, painted
  pixel count, and exact differing pixels against Standard. Tile hashes
  cover the whole scratch layer in native byte order including empty tiles.
  Timeouts and errors are separate. A missing reference or no mark cannot
  establish equality. All durations ending in Us are microseconds.
- Run `./tipstroke test --no-pub test/ink_device_test.dart test/ink_metrics_test.dart test/ink_cases_test.dart test/ink_report_test.dart`.
  The Flutter host exercised the editor menu and 48 trials with no external
  inputs. Private quick and stress runs with an imported shelf completed 64
  and 184 trials respectively with matching input and final pixels.
  Source coverage was partial. On the stress burst the first sampled
  change took 102.4 ms in Standard and 4.5 ms in Viewport. Commit took
  96.3 ms and 231.8 ms respectively. The worker appeared in 14 frames.
  The test clock pumps simulated frames. These are individual debug host
  observations useful for validating the counters. Recheck on a cool
  release device before ranking modes or changing defaults.

### Rendering research and next experiments

- [Krita Instant Preview](https://docs.krita.org/en/reference_manual/instant_preview.html)
  and [GEGL mipmaps](https://www.gegl.org/features.html) illustrate a
  cheaper intermediate image. Viewport already reduces the visible grid
  on a worker. If the grid misses most heavy frames, test a persistent
  worker and scale hysteresis driven by preceding frame times. If users
  notice a jump, check the full-input interim pairs on textured brushes
  before trading more detail for speed.
- [Krita performance settings](https://docs.krita.org/en/reference_manual/preferences/performance_settings.html)
  describe vector optimizations. [MyPaint tiled surface](https://github.com/mypaint/libmypaint/blob/master/mypaint-tiled-surface.c)
  queues tile operations and flushes before color reads. Standard, Sliced,
  Visible first and Row cache still execute ordered final paint on the UI
  isolate. If engine time and lift dominate, prototype independent dry
  tile batches in a persistent native worker. Preserve stamp order per
  tile and synchronize before any wet pickup or secondary read. Test
  scalar and SIMD results byte for byte, including transfer costs.
- [Android low-latency input](https://developer.android.com/develop/ui/views/touch-and-input/stylus-input/advanced-stylus-features)
  supports a small front-buffer overlay and input prediction. Live
  preview, Shape preview and Frame first draw temporary Flutter feedback.
  A native overlay would need separate event reconciliation and cancellation.
  First measure physical latency when Flutter samples look fast.
- [Procreate's history](https://procreate.com/insight/2021/10-years)
  confirms a Metal-native engine. It does not specify scheduling. A resident
  GPU tile backend would require batched ordered blends, synchronization
  with undo and export, and numerical tests on both mobile hosts. None of
  these eight choices claims GPU brush rasterization.

## Wet paint reservoir

In Tip Studio, open Advanced on a Stamp tip and enable **Wet paint reservoir**.
Use Dilution for water, Charge for fresh paint and Attack for pressure-sensitive
deposit. Increase Pigment pickup to carry underlying color. Pigment grade
changes combined mask contrast. Wetness jitter varies water deterministically.
The off state preserves the older transfer and center pickup.

Each symmetry copy starts a fresh [well](../lib/wet_paint.dart). During the
existing dab pass it accumulates contact coverage and alpha-weighted RGB
from the active pre-stroke tiles. Empty paper adds no pigment. The next
impression exchanges pigment according to distance in diameters. Fresh
and carried paint deplete independently. Lift restores charge. The response
constants and grade curve are TipStroke estimates. This is transport of
color without subtracting paint from the source or simulating diffusion.
The primary owns paint in combined brushes. Linked-color layers retain their
single ink. No additional mask scan, timer or canvas-sized buffer is needed.

Private debug CPU measurements for a 56 px, 60-segment crossing used two
warmups and seven alternating pairs with local sources. Median whole-stroke
times with legacy versus reservoir settings were 19.3 to 22.4 ms, 166.3 to
182.6 ms and 14.4 to 15.9 ms. The cost depends on contact area. These
are host measurements excluding presentation. Across 41 ramps with and
without local sources, the 38 dry imports matched earlier pixels in both
runs and all 82 tips matched their own portable round trips.

## Desk preview

During a live stroke, the painter sends footprints that reach outside the page to a temporary path before clipping raster work. The guide reuses the computed axes, angle and stamp locations. Glass and pixel tools supply their swept segments. The editor keeps up to four chunks of 512 footprints with no off-page tiles. The guide approximates texture, transparency and soft falloff with solid shapes. When a video cel or image needs preparation, the initial approach uses geometry alone until the pen crosses the page.

## Fast paths for overlapping marks

- Opaque built-in round and chisel tips fill the exposed scanline intervals. Keep the previous opaque interior only while pigment and geometry agree. The antialiased edge still uses the original nib equation.
- A canvas-anchored, binary grain with a one-pixel sample grid and power-of-two repeat lets opaque round stamps skip the previous interior too. The factory Manga brushes qualify. Rotating, soft or partially transparent textures retain the general painter.
- Opaque square pixel marks fill the union of the exact Bresenham stamps per row. Preserve integer tie handling, clipping and the original background of provisional lines. Dither, reference paint, restricted layers and translucent marks retain cell-by-cell handling.
- For deliberate soft circular stamps, compare maximum-coverage dabs only where the new contact can improve coverage. Gaussian ink still accumulates every particle. Tilt grain uses the original grain and blend equations inside the ellipse. The glass painter fetches depth, background and writable tiles once per row fragment.
- See [brush raster regressions](../test/brush_fast_paths_test.dart) for pixel checks against the previous painter and against a full-canvas selection that forces the general path.

## Optional brush review ideas

Use these suggestions when comparing candidates in Experimental. Inspect taps, slow curves, rapid turns, pressure transitions,
retracing and pen lift against light, dark and painted backgrounds. Check
tile seams at high zoom, previews against committed strokes, undo, recording
and a brush-file round trip. Measure frame and lift costs at representative
sizes on release devices. Check the actual feel with a stylus on both mobile
hosts before promoting a tip. Synthetic timing alone cannot establish that.

## Brush stress tests

Use **Manage library → Test default tips** to compare releases on the same device. **Test visible tips** includes user tuning. Individual tests also use the tuning under review. All use fixed document diameters independent of the saved size. Stress v2.2 keeps the v2.1 curve and sweep. Pencil tips, Sketch pencil and Tilt shader also run **Side**, the fast sweep with 1.2 radians of tilt and pressure varying from 20% to 65%. Side counts toward the worst time and includes its own timeout and no-mark detection.

- The [shared runner](../lib/brush_performance_run.dart) snapshots the selected tips and runs one size at a time in a worker isolate. Closing the panel leaves the queue active. A host that loses its background allowance pauses the queue and invalidates the interrupted size. Reports flag runs during which the app left the foreground. See [background controls](BRUSH_LIBRARY.md#brush-performance-in-the-shared-editor).
- Ordinary brushes use 16, 96, 512, 1,024, 4,096 and 65,536 px. The last two cover the slider maximum for the reference canvas and the Tip Studio ceiling. Pixel tools use 1, 8 and 32 px. Intermediate sizes matter because oversized dabs clip against the canvas and spacing can increase with diameter.
- Each size runs a variable-pressure and tilt curve plus a fast full-pressure sweep with reversals. Compute speed from the sampled path. Warm up, then time four passes with alternating colors over existing paint at 1× on 1,024 × 768. Each path measures 48 frames of two 120 Hz samples, including pen down, lift, stroke capture and history. Each path has its own 750 ms work budget checked between samples. Timeouts still allow larger sizes to run.
- A timeout indicates that the full path exceeded the cumulative work budget. The report gives the number of completed measurement frames out of 48, excluding warmup. The peak covers only observed frames and timed-out paths have no reported p95. Rank by number of timed-out paths first. A “no mark” entry means no measured pass changed a tile, which can happen when a large scattered stamp lands outside the canvas.
- Expand a brush for p95 by path and peak frame time. The worst p95 controls the rating, with warnings at 8.33 and 16.67 ms and an additional spike warning for otherwise smooth results. Incomplete tests cannot earn Smooth. Copy report includes every size and path. Compare runs with similar thermal conditions, preferably on a cool device in release mode.
- This measures CPU paint only. Check GPU composition, input latency, zoom, large layered canvases, sustained heat and actual 60/120 Hz stylus feel separately. A desktop debug result is only useful for investigation.
- From the repository root, run `TIPSTROKE_CSV=/tmp/tips.csv flutter test tool/factory_stress_test.dart -r expanded` to capture a local sweep. Use a fresh output path.

### Textured stamp performance

For normal, hard-edged image stamps with grain treatment, the shared CPU painter walks clipped tile rows, computes the row transform once and tests the image before sampling grain. The pigment can still vary by dab. Selections, locked or linked layers, alternative blends, combined tips and reduced-resolution previews keep the general path. Smooth shape sampling uses the same four texels in the same order for primary and secondary impressions. No buffer scales with stamp diameter.

Canvas grain and unrotated moving grain reuse horizontal texture coordinates for every row and vertical coordinates for every column. The scratch space is two 4096-entry unsigned integer arrays and one double array (64 KiB), allocated once on first use per sketch. Very short spans, wider clips and rotated grain retain independent sampling. The 4096 threshold controls scratch reuse only. It does not limit coverage, tip size, texture resolution or spacing. A full-strength Multiply mask can suppress primary sampling at zero secondary coverage. The secondary still visits those pixels to maintain the same history. On eviction, the existing 48-block FIFO clears and reuses the oldest 20 KiB block.

The [regression](../test/image_stamp_test.dart) uses a full selection as the reference. For local stress checks use one unchanged pack with a dense moving grain, a scattered pair and a tilted image stamp. Run the worker serially three times at all six diameters. Compare completed frames first, then p95 for completed paths. Check changed pixels separately. A large stamp can cover the viewport with a transparent portion of its shape, or miss the viewport entirely.

On the private dense stamp the first six 96 px sweep samples place 143 impressions and test about 1.32 million shape pixels. At 512 px the same sweep prefix places 27 impressions and tests 6.03 million pixels even after clipping. The 96 px scattered pair scans 2.97 million recent mask entries in its sweep prefix. Overlap, chronological wet pickup and sparse mask history remain expensive. Parallel tile work would have to preserve dab order and synchronize pigment reads. Validate with pixel comparisons before changing the rendering backend.

### Host comparison against d2b872e

Two alternating before/after runs used the same private ZIP converted with generated fallback sources. The device pack and source versions are uncertain. All 41 pressure ramps and all 96 tile payload checkpoints per run matched across builds. These numbers measure Flutter host CPU work, excluding display, input queue and device thermal effects.

The 4096 × 3072 run reused Stress v2.2 coordinates, pressure, speed, tilt and alternating ink. Each path had one warm-up and three measured strokes. Each stroke used the full 24 samples at 16/96 px and the first six at 512/1024 px, with finish included. Across both runs, each build had 1080 two-sample batches. The mix is weighted toward small tips. Times below include both curves and sweeps.

| Diameter | Median ms before → after | p95 ms | p99 ms |
| --- | --- | --- | --- |
| 16 | 3.3 → 3.0 | 20.7 → 17.6 | 25.2 → 23.5 |
| 96 | 22.6 → 18.9 | 92.6 → 74.6 | 119.0 → 89.6 |
| 512 | 66.1 → 44.0 | 619.6 → 593.4 | 761.9 → 696.0 |
| 1024 | 84.4 → 60.5 | 347.0 → 250.5 | 448.4 → 260.0 |

Batches above 16.67 ms fell from 464 to 421. Some individual spikes worsened, including the 16 px dual sweep maximum (28.6 → 31.1 ms). Peak sampled process RSS was 294 and 295 MiB before, 337 and 294 MiB after, including test and hashing overhead. No process memory saving is established. Separately the stock 1024 × 768 worker completed 17–21 → 25–27, 6–7 → 9 and 21–25 → 30–33 of 48 sweep frames at 96 px for the moving texture, scattered pair and pencil respectively. All still timed out at this size.

An isolated Linux FFI experiment used a synthetic 128 × 128 bilinear alpha mask with source-over, a resident mask and tile copies both ways. Median times over nine groups of 512 passes were 159/1179/4786 µs per 1/8/32-pass batch in Dart AOT and 86/685/2737 µs in scalar C with contraction disabled. Output bytes matched. This only measures the inner operation. Full-color sampling, wet pickup, synchronization and presentation were excluded. No native code is in the app from this experiment.

### Next performance gate

1. Trace input arrival, ordered CPU batches, dirty tile transfer and presentation separately on release hardware. Use 16 and 96 px sweeps and one 512 px burst. Include long sessions, lift and cancellation.
2. Prototype a persistent raster worker for independent image stamps with immutable source data and a bounded FIFO of ordered sample batches. Coalesce presentation only. Publish changed 128 px tiles with a revision and retain the pre-stroke tiles once. Fence completion before undo, layer changes, replay capture, autosave or export. Keep a synchronous fallback while testing. Parallel tile jobs require an identical order within each tile. Cross-tile wet pickup and mask eviction currently depend on earlier writes and must remain serialized.
3. Compare a batched native kernel against Dart AOT including ownership transfer, scheduling and upload. Android needs ABI-specific libraries and iOS a linked signed device and simulator build. Verify scalar rounding, disabled floating-point contraction and identical premultiplied output before evaluating SIMD. GPU compute needs ordered writes, consistent texture filtering and a readback strategy for CPU history and interchange. Require byte-identical results, lower tail latency and bounded memory on both hosts before shipping any alternate backend.

## Native Android implementation

`BrushPreset` is versioned serializable domain data; rendering is separate. The v2 schema contains an ID, name, engine type, base size, opacity, hardness, spacing, stabilization, pressure curves, and an optional speed taper. Texture assets, scatter, flow, dynamics, rotation, tip/grain references, and richer blend behavior can be added through schema migration.

Current presets:

- Pencil: a narrow graphite tip driven by pressure, tilt, barrel orientation, speed, bounded edge variation, and procedural clustered paper tooth.
- Ink: a smooth solid nib with clearly visible pressure response and independent entry/exit tapers, tuned toward a pointed Baskerville-style line.
- Airbrush: one native blurred raster mask, with pressure-controlled size and opacity plus hardness-controlled feathering.

Pixel tools are a separate transient rendering mode over the same sparse raster layers. Pixel draws a connected freehand path on integer document cells; Line joins the first and latest contact with a straight grid line; Shade draws a stable 50% checkerboard dither along a freehand path. Their sizes start at 1 px on 16–128 px canvases and are integer square footprints. The native wet preview and tile commit share the same painter, with antialiasing and mask blur disabled. Switching back to a regular brush restores that brush's saved tuning. Pixel tool choice does not alter the project format.

Pencil and Ink use the experimental custom-brush API pinned to Jetpack Ink `1.1.0-alpha08`. Ink meshes are rasterized into sparse tiles and discarded. Because the experimental Ink opacity and tilt targets are not visually dependable in the wet Pencil preview on all devices, Pencil feeds an effectively transparent Jetpack Ink authoring stroke while TipStroke's native sparse-tile renderer applies pressure, tilt, and barrel orientation immediately. Those exact live pixels become the permanent raster at pen-up in one bounded undo transaction; Pencil is never replaced by a differently smoothed or textured mesh after the stylus lifts. The alpha API is intentionally isolated in `TipStrokeInkBrushes`, so version churn does not enter the domain or persistence layers. Airbrush uses the native raster path described below because Ink cannot finalize its required single stamped falloff in the pinned release.

Airbrush does not use multiple Ink coats. It follows the same native Android blur technique as the soft eraser. With opacity pressure disabled, all sampled widths are joined into one filled stroke silhouette before one `BlurMaskFilter` pass. With opacity pressure enabled, variable-alpha segments first form an unblurred coverage mask using source replacement. The combined mask is blurred once and tinted only when composited. Blurring each segment separately can leave colored ridges around overlapping caps. The pressure mask uses document-aligned 256 px scratch tiles with a blur halo, keeping temporary allocation independent of stroke length and matching preview and committed tile edges. Both paths produce one continuous center-to-edge falloff like Procreate's Soft Airbrush. At 100% opacity the body covers underlying color while the edge fades continuously; hardness reduces the blur radius toward a hard edge. The native wet preview redraws only the current in-memory stroke; pen-up rasterizes only intersecting sparse tiles and creates one bounded undo transaction. The permanent result retains exact canvas-pixel resolution like every other raster mark.

Pencil treats the size control as shading capacity rather than the diameter of its upright point: the round HB point uses only 18% of the selected size, while the side contact can grow from that point to 10× on its long axis and 6.5× on its short axis before the user-selected tilted-size boost is applied. Its default shading-switch response keeps ordinary point drawing stable, then smoothly changes into side shading between user-selected start and full-shading angles. The optional gradual response retains the continuous aggressive ease-out curve from a small dead zone to a selected full-shading angle. Both are bounded to the observed Android tilt range of 0.08–1.2 radians (about 5–69°). Tilt rapidly decouples contact width from pressure—the exposed side of a real pencil remains broad under a light hand—while deposition falls to 62%, leaving pressure to control darkness more than shade width. Barrel orientation rotates the anisotropic contact, and fast movement can taper size/opacity. Upright lines use subtle, fine paper tooth so light strokes remain connected; tilted contacts use fine, continuous-tone graphite grain without large mottled patches or binary white flecks. Density and edge variation remain deliberately small so texture does not deform the silhouette. Current and historical motion samples retain their own tilt and orientation, so fast shading strokes do not collapse to the final pen angle. The native renderer filters duplicate positions, overlaps adjacent contact quads by less than one pixel, and fills their corner wedges instead of exposing one oval per input sample. New segments carry prior tangent context but never redraw an already-finished segment, so Android event batching cannot leave corrected ghost edges, corner gaps, or dark bands. Source replacement happens on an isolated sparse scratch layer; pen-up composites that scratch layer into the selected layer once as one bounded undo transaction. Only new segments and intersecting sparse tiles are processed, and the grouped layer preview keeps wet and dry pixels visually identical. Conservative stroke bounds cover the widest rotated tilt mark so sparse tile edges cannot clip it.

Erasing paint is `BlendBehavior.ERASE` and uses `PorterDuff.DST_OUT`, never the background color. Opacity and pressure scale the removed coverage instead of being ignored by `CLEAR`. Bounds include the soft-edge halo regardless of the selected brush engine. Erasing an imported image instead paints into a sparse original-resolution mask; the encoded source asset is unchanged. The default Android eraser uses its adjustable radial falloff. Choosing an eraser tip stores its ID independently of the drawing brush. Custom stamps use their shape, grain, spacing and dynamics with destination-out blending. Legacy and Ink presets supply raster masks for erasure. Android and iOS share these mask definitions.

Animation stroke recording builds cumulative sparse raster cels from the captured input samples. Each cel contains the line up to that frame's assigned progress; the frame tiles remain the permanent source of truth after recording. The reveal pass uses the native `StrokeCanvasPainter` path rather than retaining Ink objects in the project. Inspect a recorded Ink stroke on a device for any visible difference between the wet authoring stroke and the finished frame sequence.

Brush Studio exposes edge hardness where supported, pressure affecting size, pressure affecting opacity, and optional faster-stroke taper. Pencil additionally exposes point size, a choice of shading-switch or gradual tilt behavior, angle controls for that behavior, tilted-size boost, side-contact opacity, and graphite grain. Switch mode directly controls the angles where shading starts and becomes full; gradual mode directly controls the full-shading angle. Tilted-size boost ranges from 0% (the upright point and tilted contact have the same dimensions) through subtle intermediate expansion to 400% of the built-in side-contact expansion. Combined with point size, this allows a near-one-pixel upright point to grow into a very broad shading contact. An always-visible simulated stroke runs from 0° to 69°, marks the selected response angles, and updates with every Pencil setting. Its separate hover calibration square reads `MotionEvent.AXIS_TILT` directly without requiring screen contact, previews the active response, displays the reported angle, and maps the held angle to the switch threshold or gradual full-shading angle. Disabling a pressure response, setting tilted-size boost to 0%, or setting Pencil side opacity to 100% omits the corresponding no-op Jetpack Ink behavior node because the Ink API rejects constant target ranges. Size and overall opacity remain direct canvas controls. Tuning, calibration, size, and opacity persist locally per built-in brush, while the eraser has an independent remembered setup. Named custom presets now live in a separate local brush library with detailed creation/editing and portable sharing; see [Brush library](BRUSH_LIBRARY.md). This does not expand the document format.

Opacity uses a separate pressure channel from size. Ink treats a rapid collapse toward zero across the final 120 ms as lift-off noise and reuses the last stable opacity pressure; raw pressure remains unchanged so size can still taper naturally. Sustained low-pressure drawing before pen-up remains unchanged. Ink finalization rebuilds the temporary mesh without its experimental opacity modifier, then applies the corrected bounded raster pressure mask. Pencil applies pressure directly in its live raster renderer and stabilizes only the terminal sample, so pen-up never retroactively changes pixels that were already shown.

## Experimental dependency

Jetpack Ink 1.1 custom brushes are alpha API. TipStroke accepts that source-compatibility risk during the pre-release period and pins an exact version. Upgrades require device checks for family construction, texture rendering, live/final handoff, and project reopening. Project files contain raster pixels and versioned TipStroke brush settings—not serialized Ink objects—so an Ink API migration cannot invalidate existing artwork.

`SelfOverlap.ACCUMULATE` and `StampingTexture` require the hardware mesh renderer on Android 14+. Drawing them directly to a software `Canvas(Bitmap)` can produce an empty result. The original Airbrush retains its blurred raster path. The separate Jetpack Ink comparison brushes use a hardware tile target for finalization, described below.

Eraser gestures still use a cancellable sparse-tile transaction while the pointer is down because Ink does not author a clear-blend stroke over the already-composited lower layers. Only the new segment and intersecting tiles are processed. The normal live eraser computes a continuous capsule falloff directly in the reached pixel rectangles, interpolating pressure-driven width and opacity between sample endpoints. Adjacent segments share endpoint widths and the same radial falloff, so separately blurred caps cannot leave seams. The live eraser ignores speed taper: moving faster must not narrow the contact at event boundaries. Hardness controls a smooth radial feather with a one-pixel antialias transition at a hard edge. Selection/reference-constrained and pixel erasing retain their clipped mask path. The normal path retains coverage plus nearest-centerline distance per reached pixel. Width and opacity come from that nearest segment, with stronger coverage winning equal-distance ties. As the line continues, its pressure gradient replaces the provisional rounded endpoint, including reducing provisional coverage when pressure falls; retaining the strongest endpoint forever would leave circular opacity bands. Coverage is applied against the touch-down snapshot, so samples do not accumulate erasing and completed earlier gestures remain intact. Constrained/pixel erasing retains its maximum-coverage mask. Lifting and starting another gesture can erase further. Cancellation restores before snapshots and pen-up records one bounded undo transaction; both release the temporary coverage masks.

## Replay compatibility

Process recording v1 stores complete brush parameters rather than mutable preset IDs alone. `ReplayPainterV1`, `ReplayBrushMathV1`, and `ReplayInkBrushesV1` are frozen compatibility implementations, including texture generation and pressure/tilt math. Never update them to match a new brush look. Introduce a new renderer version and keep v1 dispatch for earlier actions. Any new production brush algorithm must update recording dispatch as part of the same change; production-vs-replay pixel tests guard that seam.

Native Ink is pinned to 1.1.0-alpha08. A dependency guard test requires explicit compatibility review before upgrading it; a string version tag alone cannot preserve an old native implementation. Run the connected native round-trip test and retain compatibility or migrate recordings before removing native support. Checked-in `recording/v1.tsr` and `v1.png` fixtures guard older raster recordings independently of current presets. Do not regenerate these fixtures to accommodate a brush change.

### Pencil ends and closed shapes

Continuous Pencil strokes terminate in the same textured contact ribbon used
along the stroke, without separate oval end stamps. A stationary tap uses a
textured, bevelled nib footprint. Once that tap becomes a moving stroke, its
provisional sparse dot tiles are replaced once by the ribbon; normal subsequent
samples continue to render incrementally. Tap texture uses the same tint/grain
composition as the ribbon.

Fitted closed outlines repeat their first point exactly. Closed Pencil ribbons
join the final tangent to the initial tangent instead of drawing terminal caps;
closed Ink/erase outlines use a closed path rather than overlapping endpoint
stamps. Fitted closed shapes use average contact pressure/tilt and disable speed
taper to avoid a visible pressure discontinuity at the seam. No new persistent
shape types or project schema fields are required.

The existing version-one process replay painter predates the joined Pencil
ribbon and exact closed outlines. New recordings store the affected sparse
raster tiles for those strokes, and for the corrected Airbrush and eraser rendering, so replay matches the committed artwork exactly;
older recordings keep using their original version-one drawing commands.

## iOS compatibility brushes

UIKit joins successive contacts in document coordinates. Ink interpolates radius and
opacity along each segment. Pencil also interpolates the oriented contact ellipse
and samples graphite grain in fixed paper coordinates. Calligraphy, solid round
non-particle Ink presets and the standard Ink-tip eraser use the same continuous
coverage path. A stroke tracks its peak coverage per reached pixel, applying only
the increase at overlapping joins. A new stroke starts a fresh mask. Airbrush
retains its soft falloff. Particle presets, patterned tips and custom stamps
keep their authored spacing and dynamics. Brush settings are frozen at touch-down.
The tip specimens use these same native renderers.

## Shape-and-grain custom brushes

Schema 3 adds the optional `BrushPreset.stamp` definition. New brushes start with
this renderer independently of the legacy Pencil/Ink/Airbrush algorithms. Sources
are immutable grayscale coverage maps in `:core`; Android prepares a shape mask and
a repeating grain shader once per live stroke. `StampPath` carries spacing,
arc-length taper/fade, and deterministic per-stamp jitter across MotionEvent
batches. Pressure, speed, tilt, color dynamics, scatter, count, and source placement
are real rendering inputs. Custom strokes paint only new marks into reached sparse
tiles; pen-up commits one undo transaction without rerendering the stroke. Sources
are decoded before selection, with no pointer-time file IO. Stroke bounds cover
maximum size/tilt/scatter. Reference and selection clipping retain their native paths.

The built-in Calligraphy tip uses a smooth elliptical stamp with a 0.16 aspect
ratio and a fixed −35° rotation in document coordinates. Pressure scales the nib
from 62% to full width at constant ink flow.

Custom rendering dispatch precedes the legacy engine selection. Process recording
captures exact sparse patches for these strokes, and the frozen v1 command codec
rejects a stamp definition rather than dropping it. Existing recorded v1 brush
algorithms and project raster pixels are unaffected. See [Brush library](BRUSH_LIBRARY.md)
for source limits, authoring controls, and package compatibility.

## Brush size units and broad soft coverage

In the shared editor, open **Brush size unit** in Settings or the canvas three-dot menu to choose **Canvas pixels** or **Screen size
(dp)**. This is one locally remembered preference shared by regular/custom brushes
and eraser, independent of saved brush definitions and project files. Canvas pixels
remain the default. Screen mode resolves `size × display density / camera zoom`
into document pixels at touch-down, so the nominal tip keeps its visible diameter
across canvas resolutions and zoom levels. Pressure/tilt still shape that nominal
tip. Hover and adjustment previews use the same conversion. The stroke retains its
resolved size through completion. The number is reinterpreted when switching units;
existing artwork and brush packages are not resized. Shared pixel tips round the resolved diameter to 1–32 canvas pixels. Smudge uses canvas pixels. The iOS dock offers the same choice using
UIKit screen points. It divides the point size by the native viewport zoom at touch-down.

Custom stamps without effective grain use a filtered shape-bitmap blit and reuse
unchanged tint filters. Fixed size/angle/tint tips additionally bake that transform
once into a reusable tip bitmap capped at 1024 × 1024; dynamic tips retain their
per-stamp transform. The extra filtering can slightly change edge antialiasing. Grain-enabled stamps retain their world/stamp grain shaders.
Neither spacing, flow nor the number of overlapping stamps is reduced for speed.
Tiny document-space tips use subpixel stamp spacing instead of a one-pixel floor.

The wet Airbrush samples visible coverage plus its blur halo in a reusable buffer
of at most 1024 × 1024 pixels, using the camera zoom to avoid unnecessary offscreen
resolution. It blurs that mask once per draw rather than rebuilding it for each
visible document tile. A long stroke still costs time proportional to its sample
count. Preview sampling can soften fine detail at extreme zoom-out; pen-up uses the
permanent tile painter. For very broad soft tips, that painter samples only the soft
coverage on a power-of-two grid and interpolates it into full-resolution raster
tiles. The grid is chosen by softness, not by canvas resolution or camera zoom;
hard edges retain full-resolution sampling. This intentionally approximates broad
blur coverage to bound temporary memory. Existing artwork and frozen v1 replay
renderers are unchanged; newly authored raster patches retain the new pixels exactly.

## Android Jetpack Ink comparison library

Schema 4 adds optional platform-independent `BrushPreset.ink` settings, mutually
exclusive with `stamp` and restricted to the INK engine. The original built-in
list remains unchanged; `libraryBuiltIns` also includes four Ink comparison tips.
`TipStrokeInkBrushes` translates the settings into custom tips, behaviors, and
solid, tiling graphite, or soft stamping paint. Smoothing maps to a 1–30 ms native
window (Ink rejects zero). Pressure curves use a 33-point piecewise-linear approximation of the saved power
curve, with denser sampling at light pressure. Accumulating tips always use
particles: the pinned engine retains the initial contact size with continuous
ACCUMULATE geometry, so particle geometry is needed for changing pressure/tilt.

The supplied Jetpack Soft preset uses 0.02 base-size particle spacing and 0.03
flow (previously 0.08 and 0.12). Ink measures spacing against the selected size,
not the pressure-reduced tip: the old spacing reached 40% of the tip diameter
at the default 20% size floor, exposing periodic stamp bands. The new spacing
is 10% at that floor. Quarter flow approximately preserves buildup with four
times as many particles; it does not make this accumulating spray identical to
Airbrush's single blurred silhouette. Existing custom/saved definitions retain
their chosen spacing and flow. Existing raster artwork and recorded patches do
not change. A focused Android 14 device check measured at most 4/255 interior alpha
variation across 16 straight-stroke cases. Subjective wet/final visual and
sustained-stroke performance validation remain required.

Keep the original Airbrush as the default soft painting tool. Specialized native
renderers share the document, tile storage and history; a single brush algorithm
is not a quality requirement. Consolidation should follow measured parity in
stroke appearance, wet/final handoff and latency, rather than replacing the
smooth Airbrush with accumulating Ink particles just for implementation uniformity.

Ordinary freehand input goes directly from MotionEvent to InProgressStrokesView.
Completion renders the finished native mesh through HardwareBufferRenderer into
a reusable 256 × 256 target, then composites its pixels into reached raster tiles.
This preserves the mesh-only opacity and texture features that the software Ink
renderer cannot handle. The raster tile snapshots still provide undo, persistence,
and exact process replay. No Ink objects or GPU buffers become project data.
New definitions bypass the legacy Ink pressure-mask correction.

Thumbnail, sample, fitted-shape, reference/clip-constrained, and animation painters
use the same family construction and hardware tile renderer. These auxiliary paths
can rebuild whole stroke geometry and have higher cost than ordinary native wet
authoring. Pixel tools and erasing keep their existing rendering semantics. The
comparison brushes require API 34; there is no silent CPU brush substitution on
older Android. Native instrumentation checks real rendering, preview/commit pixel
agreement, and undo/redo; host tests cannot load Android Ink's JNI implementation.

## Android device-driven acceleration

Freehand stamp tips, including Calligraphy, Manga, and imported tips, accumulate
each new batch directly in the active layer’s sparse tiles on every Android
version. Moving into another tile keeps the earlier marks visible. Lift retains
the painted pixels as one undo transaction and cancellation restores the touched
tiles. Jetpack Ink particles use a circular mask on quads to reduce geometry.

Pencil and ordinary eraser raster work is grouped once per display frame while
preserving every input sample. Pencil allocates tiles from its actual contact
geometry. Eraser reads and allocates from its pressure-dependent outer radius and
uses a native C++ implementation of the existing nearest-centerline pixel kernel;
device differential tests require identical output to its Kotlin fallback.
Soft Airbrush commits share blur halos across 4 × 4 tile regions and record
exact replay patches. These changes preserve sparse permanent raster storage;
large pen-up commits are still synchronous. See `PERFORMANCE.md` for physical
measurements and their limits.

Canvas brush size controls now reach twice the canvas diagonal (at least 4096,
at most 65536 document units), allowing broad tips to cover the canvas with one
centered dab at full pressure. Pixel tools retain their 1–32 range. Large size
sliders use exponential travel; +/- still change by one unit. Preset persistence
and import accept the expanded sizes. Stamp-tip caches remain capped at 1024 px;
large dabs use the existing sparse tile renderer, without full-layer copies.

## Layer color blending and harmony

Android layer controls offer 17 native blend modes independently of a brush's
paint/erase behavior. Clipped layer output is blended with its backdrop once;
coverage masks ignore blend mode. For non-normal ink layers, the existing native
raster wet-preview path composites the stroke inside its layer; pointer samples
remain native and no Compose state is updated per sample. Sparse painted tiles
remain the permanent source. Color Harmony suggests five HSV hue relationships
without changing brush rendering. See [COLOR_FEATURES.md](COLOR_FEATURES.md) for
usage, Procreate sources, and the explicitly unimplemented color tools.

## Apple adapter

The Apple app now consumes the core built-in presets, pressure curves and pencil
shading response through `NativeBrush`. The wrapper is immutable for an entire
stroke. Its UIKit/Core Graphics renderer paints sparse tiles and supplies native
soft dabs for Airbrush, round Ink/Eraser marks and tilt-sized Pencil marks. This
shares parameter semantics, not Jetpack Ink/stamp renderer output. Graphite grain,
speed taper, stabilization and custom/Jetpack tip rendering remain unimplemented
on Apple. Brush JSON encoding/validation is shared in `core/brush`; iOS uses it for
local tuning preferences and Android uses it for existing library/pack workflows.

## Native Apple stamp adapter

Android and Apple now generate shape/grain coverage through core `BrushTip` and
place stamps through core `StampPath`. UIKit prepares native masks outside input,
then renders each sample batch into affected tiles. Imported source coverage and
shared dynamics travel in the same brush packages. Apple's adapter for Jetpack Ink
brush definitions approximates texture/flow/aspect/tilt with native stamps; Jetpack
roundness, accumulation and particle behavior are not pixel-equivalent. Pencil
and airbrush remain native approximations pending device comparison. Shared preset
parameters alone are not evidence of rendering parity.

The shared legacy Airbrush and Hard airbrush use one pressure-dependent coverage
mask per stroke. Retracing before lift preserves the tip opacity. A new stroke
composites over the earlier pigment. Custom stamp flow and Jetpack particle
buildup continue to use their configured accumulation.

### Compare 4K workers

In a Development build, open **Canvas actions → Brush rendering → Compare 4K workers**.
This runs on a disposable 4096 × 4096 canvas. It leaves the selected mode,
drawing and brush untouched. Standard supplies the pixel reference. Viewport
then runs twice in each order against a worker allowed to request more tiles
for one contact. Normal drawing retains the 96-tile worker limit and exact
cooperative fallback at every diameter. The experiment uses an installed
Wet Mix at 1536 px or an explicitly labeled synthetic wet dual at 1280 px.
Compare timings only within a matching recipe, viewport and device.

Four strokes per trial have 30 samples each, five per Flutter frame. The
test skips devices without a reported layer estimate of at least 32 MiB.
The estimate is a device class budget, not measured free RAM. An expanded
plan is bounded to 320 tiles and checked against the estimate and remaining
history space before transfer. Pressure, window changes and backgrounding
cancel the run. Allow up to 30 seconds per trial and 150 seconds for the
suite plus reporting. Use Cancel to stop earlier. Timeouts are cooperative.

The latest local JSON includes the brush category and recipe hash, sampled
first change, frame gaps, release-to-commit, settling, RSS, worker admissions,
fallbacks and exact final, undo and redo comparisons. Sampling, hash checks
and export do not measure physical display latency. Only compare successful
pairs marked verified. Share the report via the existing report actions.
