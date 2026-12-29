# Performance

Use the [brush library meter](BRUSH_LIBRARY.md#brush-performance-in-the-shared-editor)
to compare CPU paint time across brushes on one device. The meter uses a
fixed 60 Hz reference even on high-refresh displays. Use the frame pacing
checks below to measure visible updates.

## Shared editor frame pacing

**Settings → Drawing → Drawing refresh rate** shows Android's current refresh
rate at open and the choices for the current display resolution. System default
leaves the window preference alone. A selected rate is a temporary hint during
input and for 400 ms after release. It persists locally across launches and
falls back to system behavior on displays without that rate. Android can
override it. This setting controls neither rendering quality nor frame count.

In Automatic (the existing default), the embedded Android editor requests the fastest advertised refresh rate at
the current display resolution during finger or pen contact. It restores the
previous window preference after the release animation, when the editor closes
or when focus leaves the window. Battery Saver and a preselected display mode
take precedence. The display and OS decide the actual rate. On a Galaxy S25,
check the refresh rate in canvas diagnostics while dragging the layer slider
and performing quick-fit. iPhones with ProMotion already opt in through
`CADisableMinimumFrameDurationOnPhone`.

During a layer opacity drag, a normal paint layer can reuse its on-screen tile
texture wherever the tile contains only that layer’s ink. Flutter applies the
slider value when drawing the image. Tiles with overlapping artwork continue to
use the pixel compositor. The renderer checks both cases on the same canvas and
checks the visible color after cancel, commit and undo. The gallery, export and
undo paths use the stored layer pixels. When the Layers panel opens, preparation of the opacity preview reserves its 128-tile cache for visible tiles where the selected layer overlaps visible artwork beneath it. A dense selected layer over a sparse drawing can find these intersections by scanning the smaller set of tiles.

The shared Pencil contact benchmark draws twenty updates on a 1024 × 1024
canvas with a nominal 256 px tip at 85% pressure. On the same Linux Flutter
test runner, the median of five warmed strokes was:

| Pencil angle | `.18` time / painted pixels | Revised Pencil time / painted pixels |
| --- | ---: | ---: |
| Upright, 0 radians | 68.6 ms / 70,309 | 5.5 ms / 6,470 |
| Side shading, 1.2 radians | 579.3 ms / 217,870 | 197.4 ms / 151,033 |

The revised tip uses the native upright point width and side-contact geometry,
so the amount of ink covered changed. These numbers time stroke processing.
S25 display frame pacing and physical pen latency still need measurement.
Run `flutter test tool/pencil_contact_benchmark_test.dart -r expanded` in
the repository root to repeat both angles.


After an edit the drawing-color shelf waits for a pause, then samples visible layers on the native 72 × 72 grid. It yields between rows after about two milliseconds of work. For a detailed image a worker clusters the small color histogram, and a newer request discards any stale result. The picker and shelf use the same sampling and clustering rules.

Editable open reuses the revision from the validated manifest under the document lock. Manifests longer than 131,072 characters are parsed on a worker. Collecting file references walks the cel maps directly so duplicated frame references do not require a second full list in memory.

The Galaxy S25 report for `0.1.0-flutter.12` identified visible lag in the quick
pinch-to-fit animation and while dragging layer opacity. Treat these as separate
performance checks. Signed emulator comparisons cover artwork state and total
workload costs. Measure gesture frame delivery and input response separately.

Use the shared editor's **Diagnostics** overlay in profile or release builds
to read p95 Flutter build and raster times over the latest 120 reported frames.
It also counts frames where either stage exceeds the interval from the reported
display refresh rate. Timings are local and the overlay is off by default. Copy diagnostics includes the hardware model, operating system version, and installed app version and build, so reports from different releases can be compared. Flutter
can deliver timings in batches. The overlay measures engine work. Use Android
FrameTimeline/Perfetto or Instruments and physical input-to-display measurements
to check when frames and ink become visible, and confirm the active refresh rate
in the device trace during the gesture.

1. Establish a profile baseline on the Galaxy S25 or comparable Android hardware
   and on Apple hardware. Use the same artwork and movement in the original and
   shared editors. Include a cold open and repeated gestures after warm-up.
2. Quick-fit from a zoomed and rotated canvas, then repeat an ordinary held pinch.
   Include a blank canvas and painted 4K/8K documents with one, four and several
   overlapping layers. Measure the first visible response, p50/p95 frame times,
   missed presentation intervals and consecutive missed frames. Inspect visible
   composite tile rebuilds and texture creation as the zoom level changes. Try
   reusing available tile textures through the animation and refreshing detail
   after it settles. Check that the end of the animation keeps the exact fit and
   restores the expected detail.
3. Sweep the layer opacity slider both ways in the same documents. Include normal
   and non-normal blend, clipping, photos, and onion skin. Record how soon both the
   thumb and the artwork follow the finger. Inspect repeated sparse composite work
   at each slider value. Try using cached input tiles and coalescing preview work to
   the latest value each display frame. The final pixels and single undo entry must
   agree with the exact compositor after release, and cancel must restore the
   original result.
4. Run the same frame checks while drawing with direct and smoothed ink, eraser,
   and 256/512 px Pencil and Smudge. Check pen tracking and pressure separately.
   Check frame presentation against the active display interval, about 8.33 ms at
   120 Hz and 16.67 ms at 60 Hz. Repeat high-frequency interactions such as opening
   Layers, scrolling the gallery and scrubbing frames, and use signed emulator runs
   to catch correctness regressions. Keep parity checks open until shared editor
   frame delivery, input feel and image correctness have been compared on hardware.

An initial `.12` Linux debug probe measured the CPU path for one opacity update
across 16 visible painted tiles on a 4K square. The median was about 14 ms with
one layer and 41 ms with four overlapping layers. Output at one-quarter width and
height cost nearly the same because the compositor blends full tiles before
downsampling. Texture upload, display presentation and touch delivery were
outside this measurement. Repeat with `flutter test
tool/opacity_preview_benchmark_test.dart -r expanded` from the repository root.

In `.13` quick-fit reuses already rendered tiles throughout the animation and
refreshes up to four cached tile resolutions per frame after settling. Newly
visible tiles use the destination overview size during fit. The opacity slider
applies the newest value at each display frame. In an ordinary raster stack, the
compositor caches the exact pixels below the adjusted layer for up to 128 tiles
for that gesture. Editing the artwork invalidates the affected cache entries.
Clipping and the saved pixels still use the same blend math. Onionskin, video,
and stacks that blend with the backdrop keep their existing compositing path.
On the same cloud workload, warm opacity updates took about 2–3 ms with one
layer and 10 ms with four. Cold preparation and whole-device frame delivery
still need separate traces.

The follow-up overlay counts new display tile preparations. The held-pinch and
quick-fit widget checks warm an 8K canvas, verify that the fit animation reuses
its textures, and check the four-tile refinement at the end of the animation.
Layer settings and the floating palette apply the latest draft at most once per
frame. Apply and Cancel discard any callback still waiting for the next frame.
The first four-layer update in the `.13` probe took about 35–36 ms with an empty
prefix cache. The follow-up keeps the lower-layer composite between adjustments
to the same layer and releases it when the panel closes. It also starts preparing
visible tiles after Layers opens, with up to two tiles per frame, and stops
preparing when the preview begins. In a cloud probe, the first update after
preparation took 10–11 ms with four layers. The opening transition, a drag before
preparation finishes, wider viewports and device frame delivery still need traces.
Run the opacity benchmark with `--dart-define=TIPSTROKE_OPACITY_CACHE=cold` or
`--dart-define=TIPSTROKE_OPACITY_CACHE=prepare` to compare first updates without
and with the preparation work already complete.

The canvas painter also skips texture-cache lookups for untouched tiles. For
example, the sparse 8K quick-fit fixture contains 24 painted tiles across 4,096
tile positions. Empty positions need only a revision check when they are visible.

Normal layers over fully opaque pixels now skip the source-over alpha
normalization. A regression test compares the result with the original blend
calculation across source alphas, mixed backdrops and five slider positions.
In two alternating before/after runs of the four-layer probe, the median for
16 warm tiles at full detail was 9.8–10.6 ms before and 7.5–8.8 ms after.
At overview step 4 it was 10.1–11.3 ms before and 7.8–9.1 ms after. These
are cloud CPU times for the compositor and pixel conversion.

The large-brush benchmark also includes a dense multicolor paint fixture and
checks its final Smudge pixels against `.12`. Run `flutter test
tool/large_brush_benchmark_test.dart -r expanded` from the same directory.

The signed Android brush probe also replays the final 250 ms swipe and reads
presentation timestamps from the Flutter SurfaceView when SurfaceFlinger
exposes them. Its JSON records the number of presented frames, p95 interval
and intervals longer than 1.5 refresh periods. It excludes the idle interval
before the swipe and reports when the surface or timings are unavailable.
The six-swipe CPU measurement runs before collecting these timestamps. The
probe then opens Layers and drags the active opacity slider for 450 ms. It
only reports an opacity measurement when the previously dark stroke is
visibly lighter after closing the panel. Its process CPU and presentation
timings are recorded separately from the brush timings.

The signed Android emulator compared the same 256 px Direct round brush in
`.15` and `.16` on a 1024 × 1024 canvas. Six 250 ms swipes used 2.03 seconds
of process CPU time in each build. This measures the Direct brush workload.
The shared stock Ink benchmark exercises a different rendering path. For a
256 px Ink brush on the same canvas size, the 20-update workload took 94 ms
before the stamp optimization and 23 ms after it, with identical saved pixels.
Physical S25 input-to-display latency remains open.
[Signed Android comparison](https://github.com/khonager/TipStroke/actions/runs/46950914911/job/143711566896)

The same signed `.16` comparison applied 32 strokes on these Android emulator
canvases. Memory is process PSS after drawing. Undo and redo counts record how
many of the 32 attempted actions the on-screen controls accepted.

| Canvas and painted layers | Original PSS | Flutter PSS | Original undo / redo | Flutter undo / redo |
| --- | ---: | ---: | ---: | ---: |
| 1024², four layers | 87.2 MiB | 144.4 MiB | 32 / 32 | 32 / 32 |
| 2048², one layer | 117.2 MiB | 143.0 MiB | 32 / 32 | 32 / 32 |
| 4096², one layer | 126.9 MiB | 153.9 MiB | 32 / 32 | 30 / 30 |
| 8192², one layer | 126.0 MiB | 166.2 MiB | 32 / 32 | 16 / 16 |

Each trial also compared the displayed ink before drawing, after undo and after
redo, and checked the saved canvas dimensions and painted layer count.
[All four comparison runs](https://github.com/khonager/TipStroke/actions/runs/46950914911)

The first `.17` Android candidate reserved an entire dense layer for undo
budgeting. It retained 32 operations at 4096² but only eight at 8192².
The replacement charges occupied cels and photo sources and reserves space for
the viewport. [8K candidate run](https://github.com/khonager/TipStroke/actions/runs/46956594869/job/143744685989)

The corrected signed `.17` build retained all 32 undo steps on the same
8192² fixture and replayed all 32. After redo, the measured canvas region
matched the painted screenshot exactly. Process PSS after drawing was
177.0 MiB, compared with 166.2 MiB for the 16-step `.16` run.
[Corrected 8K comparison](https://github.com/khonager/TipStroke/actions/runs/46961549315/job/143762390287)

A sparse 8192 × 8192 history fixture repeats 32 strokes across 3,967 document
pixels with a 24 px Direct brush. With the fixed 16 MiB fallback, seven edits
could be undone and redone. With a 32 MiB host layer allowance and undo charged
against the occupied tiles, all 32 survived. Both runs restored identical
document bytes after redoing and reopening. The artwork occupied 33 tiles.
Run `flutter test tool/capacity_benchmark_test.dart --plain-name 'large sparse canvas'`
from the repository root to reproduce this shared-engine check.

Gallery and timeline thumbnails check their time budget while compositing
tiles and scanning source rows. A 2048² canvas reduced to 16² previously did
all the work for an output row before yielding. Across three cloud comparisons
the longest uninterrupted slice changed from 57.1, 18.9 and 11.8 ms to 15.6,
13.3 and 4.3 ms. Pixels matched in every pass. These timings include warm-up
and scheduling on the cloud host. The repeatable probe lives in
`tool/thumbnail_work_benchmark_test.dart`.

The gallery grid uses static thumbnails. Opening a multi-frame drawing with its timeline visible builds a looping GIF in memory. The preview reads saved cels on demand, reuses the export renderer and limits the long edge to 384 pixels. It reduces resolution as the frame count grows to keep raw output frames within 16 MiB. Above 240 frames it samples intervals and combines their delays. Closing the preview stops remaining frame reads. A hidden timeline or a single frame keeps the detailed still.

## Original Android editor

The latency budget belongs to stylus sampling and wet rendering. `MotionEvent`s go directly to the native drawing surface—Jetpack Ink for Pencil and Ink, a native raster preview for Airbrush, and sparse tile transactions for erasing. Compose sees only occasional diagnostics/control state.

The old Airbrush approaches either replayed individually blurred segments, producing darker input-sample bands, or stacked native Ink coats, producing concentric outlines. The soft Airbrush now rebuilds only its current in-memory preview silhouette as samples arrive, applies one native blur to that union, and touches no permanent pixels before pen-up. Commit draws the same silhouette only into intersecting sparse tiles. Erasing uses incremental sparse-tile transactions: each display update rasterizes its accumulated new segments and schedules invalidation for that document region. Tile compositing rejects tiles outside the current canvas clip.

Current safeguards:

- Ink is eagerly initialized before the first stroke.
- The procedural Pencil texture is generated once per drawing surface; custom Ink families are cached in a 32-entry LRU keyed by effective tuning.
- Airbrush holds the current sample list and a bounded viewport coverage buffer while drawing; it neither copies full layers nor mutates or redraws permanent tiles per sample.
- Unbuffered stylus dispatch and motion prediction are requested.
- Canvas pixels use sparse 256×256 tiles; only intersecting tiles allocate and redraw.
- Undo snapshots cover affected tiles only. The default budget reserves a full raster layer and 32 MiB of working space within 75% of the app heap, clamped to 8–96 MiB; a single oversized edit can exceed that budget to retain its undo.
- Camera navigation is a matrix; artwork is not transformed or resampled.
- Raster tiles use nearest-neighbor presentation on canvases up to 128×128 px and at 8× zoom or above. Pixel tools paint exact integer cells into the existing sparse tiles; wet marks are drawn by the native raster view and only intersecting tiles are committed.
- Layer thumbnails fit their visible content. Exact alpha bounds are cached per sparse tile, and only dirty tiles are rescanned after paint changes; preview recomposition does not scan an entire layer or allocate a canvas-sized bitmap.
- No storage, networking, database, DI framework, or serialization exists in the hot path.
- Animation cels remain separate sparse tile stores. Holds are metadata, onion skins draw neighboring cels without duplicating them, and export renders one frame at a time on the project executor. Moving a lasso no longer allocates blank destination tiles across the lasso's full bounding box.

Animation opens only the selected frame as decoded raster tiles. Other saved
cels retain immutable disk-backed PNG handles, independent of the replaceable
project directory. A serial decoding worker prepares selection/onion/thumbnail
frames. Inactive edited cels are compressed to private working files on a separate
serial worker, one cel at a time. A copy-on-write lease pins source pixels; a
revision check rejects stale compression if the user edits that cel meanwhile.
Eviction rechecks the current/neighbor/loading pins before releasing pixels.
Cold cel undo history is cleared only after backing is available; the current and
onion range retain their bounded histories. Live drawing recording suspends
trimming until recording finishes.

Save/export snapshots share immutable backing handles; autosave hard-links PNGs
when possible and copies files otherwise. Export decodes one tile at a time.
Neither all compressed PNG bytes nor all edited raster cels need stay in RAM.
Storage failures retain original pixels, report an error, and stop further spill
attempts for that open runtime. This is a working-set improvement, not an absolute
process-memory cap: active layers, onion skins, recent edits waiting for the worker,
histories, image sources and codec buffers still cost memory. Disk use grows with
authored artwork. Weak backing leases protect in-flight snapshots; dead revisions
are swept periodically on worker writes and stale working files on first use in
the next process. Working files use private files storage, not OS-purgeable cache.
Duplicate Frame and drawing carry-forward share unchanged bitmaps with COW
mutation. Diagnostics count shared resident bitmaps once and file handles as zero
pixel payload bytes.

The debug overlay reports approximate FPS/event rate, tool, pressure, tilt, zoom, allocated tiles, last dirty tile count, undo bytes, process memory, estimated document bytes, device-available memory, and an advisory count of fully painted raster layers remaining at the current canvas resolution. Android's managed-heap class is not an absolute PSS limit: process PSS also includes code, shared pages, EGL buffers, and other graphics allocations. The advisory budget therefore preserves the observed non-document process baseline and adds 75% of the app heap class as a conservative growing-document allowance, while also respecting Android's current system low-memory threshold. This live headroom estimate is advisory and separate from the canvas layer admission limit. Memory is also sampled with the overlay off: elevated pressure appears in Layers and entering critical pressure shows a dismissible warning. Process memory is sampled at most once every two seconds to keep it off the input hot path. The overlay is off by default.

## Benchmark next

On the Xiaomi Pad 6, record input-to-photon behavior, first-stroke time, frame pacing at 60/120/144 Hz, fast-stroke continuity, tile commit time, GC/allocation traces, and handoff frames. Move raster preparation off the UI thread only with an atomic commit design proven not to introduce a handoff flash.

## Process recording budgets

No PNG/gzip encoding, disk I/O, frame rendering, or video encoding is added to MotionEvent handling. Recording retains completed command references or existing immutable tile-undo snapshots and compresses them on a dedicated serial encoding worker. Additional incremental Pencil/eraser command capture is limited to 100,000 samples per gesture, falling back to changed tiles when exceeded. The pending encoding queue has a 128 MiB estimated-memory ceiling (null deletion patches count as coordinates, not full bitmaps); overflow stops recording without dropping an action and continuing misleadingly. The compressed archive is bounded to 32 MiB/30,000 actions and stops at its limit; no unlimited undo history is retained. Raster-heavy operations can reach that limit faster than ordinary strokes. Source artwork plus an existing undo budget are separate from these additional recording budgets.

Replay retains at most 128 full-resolution tiles (32 MiB, including temporary overlays) in memory. An LRU spills exact PNG tiles into disposable app-cache files, bounded to 512 MiB and deleted when replay closes or resets. This replaces the old 128 MiB total-tile cutoff; the project archive remains bounded to 32 MiB. Preview has its own worker, so project saving/export and recording compression cannot stall it. The latest seek supersedes queued requests; cancellation is checked between actions, commands and tiles, and a partially applied action resets replay rather than skipping content. The player advances only after receiving a frame and displays completed-frame progress, loading state, and errors; exported frames are released as they are encoded. Backward seeks replay from the beginning, so long recordings may seek slowly. Durable append-only disk journaling, disposable seek checkpoints, reduced-resolution tile reconstruction, and recording reset/pause controls are follow-ups. Device input-latency/thermal testing is still required; JVM correctness tests do not establish pen latency.

An imported image adds one source-resolution PNG asset to the same 32 MiB recording archive. Transforms add only metadata, regardless of enlargement. The encoding worker decodes the source once for capture; its estimated bitmap memory is charged to the recording queue. Replay decodes visible image sources during compositing and releases each after drawing; it does not allocate enlarged image bitmaps.

Fill propagation runs on a dedicated background-priority worker in cancellable batches of up to 4 ms
or 16,384 region pixels. Tile copies needed by the worker are scheduled one at a
time on the main thread; the worker never reads a mutable live bitmap. Sparse
visited bitsets, a distance-ordered frontier, and lazily captured source tiles
avoid full-canvas/layer copies. Source pixels use a 32 MiB FIFO cache; evicted tiles
are reloaded on demand rather than rejecting a large connected region. Fill output
is bounded by the finite document (up to 8192 × 8192), not a fixed 128-tile preview
cutoff. A spill may therefore allocate a full document's raster tiles, just like
painting that area. Large results and their before/after history still require
memory proportional to the affected area.

Arrival data uses two bytes per reached pixel in sparse tile arrays, half the old
ARGB arrival storage, and is converted to one-byte ALPHA_8 masks. Arrays are released
after conversion. Two-pixel edge cleanup has its own sparse byte visitation maps;
only softened boundaries perform the more expensive local color-mixture fitting.

After preparation, commit snapshots only touched tiles under the existing undo
budget. The visual reveal uses the configured 250–5,000 ms elapsed-time clock
(default 2,500 ms) and native canvas mask
compositing; no propagation or per-pixel raster writes occur in animation callbacks.
Only visible tiles are drawn, affected tile bounds are invalidated, and later edits
bypass the effect on their touched tiles. Mask work is independent of zoom and fill
area; actual frame pacing still requires device testing. Preparation latency is
separate from animation duration and can grow with region complexity.

Color-drag preparation waits for 125 ms within a 12-screen-pixel neighborhood.
Only one speculative attempt is allowed per drag. It runs for at most about
150 ms plus the current bounded batch, then yields the executor and retains its
partial result without polling or doing more CPU work. Release resumes it;
movement away, cancellation, or detachment disposes it. Ready results still check
layer identity/revision and connected-region membership before reuse. The native
drop bloom invalidates a small screen-space area at about 30 Hz until the first preparation snapshot. The existing flood accumulates coverage in a grid of at most 256 × 256 cells; immutable loading silhouettes publish no more often than every 80 ms, with at most one queued delivery. After that, worker snapshots alone trigger preview redraws. No second flood or full-resolution layer copy is needed. Ordinary stylus hover does not trigger fill computation.

Photo editing changes a fixed 17×17 vertex mesh, independent stretch and placement metadata; it does not resample or copy a full-resolution photo per pointer sample. Gesture history accounts for both meshes (about 18.2 KiB conservatively accounted per edit, including point objects) in the existing bounded history. Source masks remain sparse 256 px tiles and are mapped on the photo's mesh triangles. Full-resolution exports run on the existing project worker. Validate warp rendering and mask-heavy photos on the tablet before increasing mesh density; current local warps have a fixed spatial resolution.

## iOS first-port budgets

The UIKit renderer allocates sparse 256×256 RGBA artwork tiles and limits their
count to 512 (128 MiB) across 32 layers. Stroke undo/redo retains at most 32 MiB
of conservative before/after tile costs; an individual stroke cannot exceed that
budget and is rolled back if it would. Display caches composite only visible tiles
in separate native CALayers and refreshes only reached tiles during input. These
caches, the in-progress transaction, save snapshots, PNG decoding and export
buffers are additional memory, not included in the 128 MiB artwork limit.

Save snapshots share immutable tile images and copy only dictionary metadata;
subsequent painting replaces reached tiles. A single serial worker encodes PNGs
and writes revision files. The editor coalesces pending saves to one latest snapshot.
A full bitmap is allocated only for explicit flattened export, capped by the
4096 px canvas limit. No full canvas/layer copy occurs per stroke. The first port
still needs device profiling for latency, memory pressure and long-session behavior.

Animation progress recording attaches to distinct sparse cel stores and captures edits on the encoding worker. Switching to an already recorded cel changes metadata rather than copying its pixels. New/replaced cels and reopening animated projects capture allocated tiles as baselines; these obey the existing queue/archive budgets. Deleted stores release recorder references. Playback-only frame changes are omitted.

Animation decoding never installs an incomplete frame as the editable target. The timeline shows loading while selection waits; the previous frame remains visible. Decode failures leave the current artwork intact. Thumbnail storage is limited to 16 previews. Resizing an animated canvas prepares all its frames before applying the resize.

Selected-pixel rotate/resize/flip previews change only a native drawing matrix. Apply snapshots only occupied selected source tiles and intersecting destination tiles, resamples once, removes empty output tiles, and retains the operation in the existing bounded undo history. Unselected pixels and shared tiles in other frames are preserved. Nearest-neighbor sampling is available for pixel art.

Playback allows only one outstanding frame selection while decoding is slow; later timer ticks do not enqueue more frame selections. Pausing cancels the pending selection so a completed decode cannot advance the visible frame afterward. Concurrent thumbnail, onion-skin, and resize requests pin their required clean frames until their completion callbacks finish.

### Live eraser updates

Normal raster erasing uses analytic segment coverage in only the newly reached pixel
rectangles. One reusable integer pixel buffer serves the gesture; sparse coverage and nearest-
centerline distance arrays are allocated only on first tile contact (one byte plus
one float per pixel). The distance field lets a continuing pressure gradient replace
its provisional endpoint without retaining circular cap imprints. There are no per-update blur bitmap
allocations, alpha extraction, or whole-tile pixel scans on this path. Coverage is
applied to the existing touch-down snapshots and released on finish/cancel. Pressure
interpolates along segments; event batching does not change the result. Constrained
selection/reference erasing and pixel tools retain the clipped mask renderer.

Native pixel tests cover long fast segments, changing pressure, sample density, event
batching, tile boundaries, cancellation, undo/redo, and replay. Device profiling is
still required to measure end-to-end stylus latency; host test timings are not a
substitute for input-to-display measurements.

Before the nearest-centerline pressure correction, on the connected Xiaomi
23043RP34G (Android 14), a warmed horizontal sweep
measured median live-update times of 1.47/8.21/29.44 ms at 48/128/256 px. The
retained mask path with a full-canvas selection measured 10.97/22.58/89.18 ms.
This comparison includes the selection clip in the baseline; it is a rendering
microbenchmark, not an input-to-display latency measurement. The largest brush
still exceeds a 60 Hz frame budget. Reproduce with
`legacy/gradlew -p legacy :drawing-android:connectedDebugAndroidTest -Pandroid.testInstrumentationRunnerArguments.class=dev.tipstroke.drawing.android.LiveEraserInstrumentedTest`.
The test writes per-device timings to `eraser-qa/update-times.txt` in connected
test additional output and verifies sample-join continuity on real Android.

The pressure-band correction has host native-graphics regression coverage for
falling opacity, simultaneous width/opacity changes, and sparse versus dense
samples. Its new device pressure-gradient test also writes a review PNG; rerun
the device benchmark before treating the earlier timings as current.

## Custom shape-and-grain brushes

Custom brush sources are bounded immutable 256 × 256 coverage maps. Image import
checks encoded size/dimensions and downsamples off the input thread. A live stroke
prepares its two source shaders once, retains arc-length sampling state, and records
newly emitted stamps into native GPU batches on Android 14+ ordinary painting;
older Android and constrained paths draw them into intersecting sparse tiles. Transparent faded stamps
allocate no tiles. Stamp count, scatter, size, source dimensions, and path-step
limits bound work; no full-canvas copies or sample-time file access are added.
The studio test pad is native and separately bounded to 16 × 2,048 samples and a
1,600 × 600 preview bitmap. Real-device profiling is still required for worst-case
large-tip, dense multi-stamp brushes.

## Imported media

Video preview is hardware decoded to a native TextureView; it no longer seeks via
MediaMetadataRetriever for each playback tick. Raster paint redraws at authored
interval boundaries, not video FPS. Source-clock UI updates are limited to 10 Hz.
Scrub UI requests are limited to roughly 16 Hz plus the final position, and player
seeks retain only the latest pending target. No video thumbnails are requested.
A video eyedropper gesture captures at most one 1280 px bitmap.

GIF preview retains one worker decoder, one in-flight request, one replacement
request, and one 1280 px bitmap. Playback can skip preview samples to preserve
source speed. Source decoder allocations are separate from these bitmap bounds.
Scrubbing creates no drawing slots or raster tiles. Only authored drawings have
metadata and sparse cels. Saved cels outside the active/next/onion range unload; edited inactive cels
spill asynchronously to disk. Active paintings, pending spills and codecs still
have a memory cost. Native pointer samples never decode media or write files.

Export still decodes/composites/encodes individual samples on a worker. Smooth
60 FPS output is more expensive than 12 FPS output; both keep the same duration.
Export holds one rendered bitmap at a time, but source codecs and the encoder have
their own buffers. There is a 36,000-output-frame limit. Measure native playback
frame drops, seek latency, memory, thermal behavior, and export throughput on
physical devices with representative long-GOP, rotated, and variable-rate clips.

Tip selection and slider endpoint thumbnails share the native raster preview view.
They render a fixed document-space sample into an output-sized cached bitmap,
recycled on parameter/size changes and detach. Endpoint definitions are immutable
copies, with no updates to the selected tip or canvas while comparing limits.
Hover labels observe UI hover events only; the drawing/input pipeline is unchanged.


## Android layer allowance

New drawing and Layers show `used/maximum Layers`. The allowance uses 75% of the
device heap class divided by the tile-rounded full-canvas RGBA size, reserves two
full layers for edits/undo, and clamps the result to 1–64. It is a conservative
admission policy, not preallocation or a guarantee against all memory pressure.
Photos count as layers; source caches, history, animation cels and recording also
use memory, so the live warning can appear before the layer allowance is reached.
A smaller canvas permits more layers. Resizing recalculates the allowance.

Add Layer and Import are disabled at the limit. Native entry points also reject
layer creation, duplication, selection copy/cut, cel copy/move, and live drawing
recording before mutating artwork. Existing documents above the allowance still
open and remain editable; new layers require deleting layers or reducing canvas
size. Permanent artwork remains sparse 256 px tiles with bounded undo.


## Reducing drawing resolution

Resize → Reduce resolution offers 50% or 25% on both axes (dimensions round up).
It resamples all raster layers/cels and scales every image transform and media
placement, without flattening layers or changing timing. Half dimensions use
approximately one quarter of the raster pixels; quarter dimensions use one
sixteenth, subject to 256 px tile rounding. The layer admission formula is
recomputed at the new size. Original image/video assets and source-coordinate
image masks remain unchanged, so their memory/storage costs do not shrink.

The operation pins original stores with COW leases, runs on the project worker,
and installs results only after every cel is ready. It uses one output tile plus
a source window at most 1025×1025 px for quarter reduction; cold source tiles decode
only into that window. Output PNGs go straight to working storage; only active
raster layers decode for commit. No full-project decode or canvas-sized bitmap is
needed. Failures during preparation preserve original pixels and dimensions.
The editor blocks drawing during preparation, clears undo/selection on success,
and stops process-recording continuation at the old resolution. Reduce is a
permanent resample: export a project copy first to preserve full-resolution detail.

## Edited video tracks

No source video is expanded into raster cels. Clip edits and the last 50 undo
revisions retain metadata and immutable encoded assets. Preview decoding is
worker-only at a maximum 1280 px edge, with one active request and one replacement;
crossfades hold at most two source decoders. Photo previews are reused until
source/preview-size changes. No filmstrip thumbnails are decoded during scrubbing.
Edited video playback currently seeks through MediaMetadataRetriever and can
drop preview frames, particularly for long-GOP footage. It keeps the wall-clock
speed; export samples every planned output frame. Sequential hardware decoding
and GPU composition remain performance follow-ups. Validate on physical tablets
before claiming production frame pacing, stylus latency, or thermal behavior.

## Dense stamps, eraser batches, and screen-sized tips

The `easy finger` reproduction is a 180 px round stamp at 0.02 spacing (one mark
every 3.6 document pixels), flow 0.5834822 and no grain. Its previous path evaluated
a composed shape/grain shader over every stamp bounding square, even with grain
disabled, and allocated a color filter for every stamp on every tile. The no-grain
path now blits the shape bitmap and reuses the tint filter. A stable size/angle/tint
also caches a transformed, tinted tip (at most 1024 × 1024 ARGB pixels), released
with the stroke. It preserves stamp count and flow; this is not event dropping or a change to the imported preset.

The direct eraser reads original/result pixels once per intersecting tile rectangle
per input batch, writes the union of changed rectangles once, and rejects more
distant centerline coverage before evaluating pressure/falloff. Two reusable
256 × 256 integer buffers serve the whole gesture. The sparse per-tile byte-alpha
and float-distance fields, cancellation, and pressure-band correction remain.

Airbrush input no longer copies the complete sample list on every MotionEvent.
Input and drawing share the UI thread; completion freezes the samples. Its preview
coverage buffer grows in powers of two to at most 1024 × 1024 ARGB pixels (4 MiB),
plus a temporary extracted alpha mask with the scaled blur halo. It is released on
completion, cancellation or view detachment. It contains coverage only, never a copy
of artwork. The full-resolution pressure painter sizes its scratch halo from actual
softness, and downsamples only broad soft coverage so its source workspace stays
at most 1028 × 1028 pixels. Sharp coverage remains at document resolution.

These changes reduce redundant work and bound soft-mask workspace; they do not
establish constant latency at arbitrary brush size/resolution. Stamps and eraser
still process reached full-resolution tiles; long airbrush strokes still replay
samples, and pen-up still commits on the UI thread. High-resolution screen-sized
strokes can reach many tiles. Physical-device input-to-display profiling is required
before claiming a frame-rate guarantee. Use `LiveEraserInstrumentedTest` and
`BrushPerformanceInstrumentedTest` for render-only timings; neither measures display
latency. Future worker commits must preserve ordered edits and an atomic wet/dry
handoff rather than mutate live bitmaps concurrently.

A temporary Robolectric native-Skia comparison against the pre-change classes on
this Linux host (3 warm-ups, 11 measured runs) gave median 219.46 → 46.00 ms for a
720-document-pixel dense round-stamp sweep at 180 px, and 32.98 → 18.56 ms for a
25-sample eraser batch on one 256 px tile at 180 px. These are host microbenchmarks,
not Android frame times or pen latency; they isolate the redundant rendering work.
Use the checked-in device benchmarks for representative hardware measurements.


## Jetpack Ink comparison path

The separate Android Ink category allows comparison without changing existing
custom presets. Ordinary freehand authoring uses InProgressStrokesView and native
MotionEvents, including pressure and prediction. Soft spray uses one GPU texture
per particle rather than CPU raster stamps during wet authoring. This is not a
guarantee of equal cost for all tips: dense particles still create geometry and
overdraw, and screen-size mode can reach many full-resolution document tiles.

Finished meshes use their actual geometry bounds and a reusable 1024 px
HardwareBufferRenderer atlas, batching up to sixteen sparse 256 px tiles per GPU
submission/readback. Strokes reaching at least 128 tiles use spatial 2048 px
regions to draw the geometry once per region rather than once per tile. Only
requested sparse tiles enter the permanent raster layer. Thumbnail
rendering retains a separate 256 px target. Completion currently runs synchronously on the UI thread;
large marks can therefore pause at pen-up. No full-canvas readback or allocation
is introduced. Creator thumbnails cache their output but rendering a changed
thumbnail also incurs readback. Reference-constrained, fitted-shape, and animation
paths can rebuild geometry. Moving ordered tile completion to a worker with an
atomic wet/dry handoff remains follow-up work, as does physical stylus latency
profiling. Emulator correctness tests do not establish hardware frame pacing.

`JetpackInkInstrumentedTest` exercises the actual pinned native families and GPU
tile renderer, confirms visible pixels and preview/commit agreement, and checks
undo/redo. API 34 is required; existing brushes retain their prior support range.


## Physical-device profiling at 5632 × 5632

`ScreenStrokePerformanceTest` schedules 250 Hz native stylus MotionEvents for a
320 ms crossing of a fitted, single-layer 5632 × 5632 document. It tests both a
180 document-pixel tip and a 180 physical-screen-pixel tip (resolved through camera
scale), twice per case, with pressure 0.7 and tilt 0.3 radians. Eraser cases start with painted tiles. It records scheduled
input queue delay, handler cost, native Ink receipt-to-draw-call timing, UI vsync
gaps, and pen-up-to-history handoff. These are synthetic software measurements,
not digitizer-to-photon latency. Two strokes are useful reproductions, not a
statistically robust thermal/endurance benchmark. The requested 120 Hz refresh was
reported as 60 Hz on both connected devices during these runs.

The earlier [Xiaomi Pad 6 baseline](performance/tablet-before.txt) at this resolution measured 2,278 ms p95 input
queue delay for the large dense custom brush and about 2–2.9 seconds for comparison
Ink handoff. The S25 comparison (SM-S931B, API 37) measured the GPU stamp/Ink changes.
The tablet was then reconnected for final native eraser, frame batching, Airbrush
commit and memory tests. The S25 report predates these final raster-path changes.

Ordinary freehand stamp tips now use the incremental sparse raster painter on
all Android versions. Each batch updates only the tiles reached by new stamps.
The canvas displays those same tiles while drawing and after lift. This replaces
the GPU display-list preview measured above, which could lose earlier marks
until lift. The historical GPU timings do not measure the current stamp path.

Solid Ink particles retain native geometry: a textured-quad experiment improved
short strokes but regressed sustained coverage on the tablet and was removed.
Fully rounded square-aspect Soft particles use their existing circular texture;
non-square tips keep native capsule geometry.

Input diagnostics publish at most 10 times per second with the overlay enabled;
with it disabled, MotionEvents publish no diagnostics into Compose. Camera and
memory notifications remain separate.

See the checked-in [S25 baseline](performance/s25-before.txt) and
[S25 updated run](performance/s25-after.txt) for measurements and remaining stalls.
Pen-up tile completion is still synchronous. An asynchronous implementation must
preserve edit order, keep completed wet strokes visible until atomic tile handoff,
bound pending coverage, and coordinate undo, save, layer changes and cancellation.
Large Pencil/eraser pixel work and synchronous completion remain bottlenecks; these
changes do **not** establish fluid drawing for every brush at every resolution.

## One-layer memory warnings

Layer admission and actual painting headroom are separate. Having no allowance
for another fully painted layer must not trigger a critical painting warning.
Warnings now compare tracked document bytes (including undo and images) to the
75% heap allowance, plus system low-memory headroom. Process PSS is still displayed
but includes driver/code/shared allocations outside that allowance. Critical means
95% document use, less than 8 MiB usable headroom, or Android low memory; elevated
means 85% use or less than 24 MiB headroom. Discarding redo on a new edit subtracts
its retained bytes, preventing phantom growth in the memory estimate.

`OneLayerMemoryInstrumentedTest` fills all 484 tiles of a 5632 square (121 MiB),
adds twelve ordinary strokes, verifies bounded history, normal memory pressure,
and undo/redo on the physical device. This does not promise unlimited history or
room for every single giant edit, photos, animation frames or recording buffers.


The earlier short-stroke tablet run is in [tablet-after.txt](performance/tablet-after.txt);
it predates the whole-canvas follow-up below and is not the final acceptance result. Pencil
and single-target eraser batches retain every input sample but update raster pixels
once per display frame, reducing redundant tile access. Pen-up flushes outstanding
samples before finalizing the undo transaction. The eraser pixel kernel uses NDK
C++ with float contraction disabled, retaining the Kotlin nearest-centerline and
pressure rules. Native/Kotlin differential tests require identical pixels, including
translucent originals and intersecting strokes. Tile buffers stay in managed code;
the native critical region only calculates one bounded tile rectangle.

Soft Airbrush commit now shares one blur halo across a 1024 px (4 × 4 tile) region.
It never caches or copies existing artwork into that buffer. The existing broad-soft
mask downsampling remains; a region's coverage, halo and extracted alpha need up
to roughly 21 MiB of temporary workspace at the largest mask scale. Only one region
is processed at a time. This trades bounded scratch space for less repeated blur
work. The resulting transaction records exact raster patches for replay.


Pencil preview allocation uses the actual pressure/tilt contact bounds (with room
for rotated corners and antialiasing), instead of the maximum possible shading
radius around every input segment. Eraser allocation and pixel reads likewise use
the kernel's pressure-dependent outer radius. This avoids allocating, reading and
later scanning large rings of untouched tiles. Rotated Pencil coverage is compared
against the prior conservative tile allocation so tighter bounds cannot silently cut off graphite.


## Sustained coverage follow-up (Xiaomi Pad 6)

`reportFastWholeCanvasCoverage` schedules 1,001 full-pressure samples over four
seconds, alternating 32 full-width sweeps across the fitted 5632 square. Tip size
is 180 screen pixels (about 718 document pixels). The eraser starts with all 484
tiles painted. Results check real coverage and memory as well as timing.

The [whole-canvas run](performance/tablet-whole-canvas.txt) demonstrates remaining
failures; passing the instrumentation means the workload completed correctly,
**not** that it met a latency target. Dense custom stamp p95 input queue delay
fell from 1,086 ms to 97 ms after caching its old RenderNode batches in one
bounded display-resolution compositing layer. The cache is rebuilt every 64
batches, capped at 2048 px per edge; full-resolution original nodes are retained
for commit. It still does not achieve one-frame latency.

Jetpack Stamp's textured-quad experiment measured 1,068 ms p95 receipt-to-draw and
12.7 seconds handoff. [Restoring native circles](performance/tablet-stamp-native-circles.txt)
measured 370 ms / 4.9 seconds. [Increasing spacing from .02 to .12](performance/tablet-stamp-spacing-012.txt)
measured 57 ms / 1.7 seconds, with unchanged flow; this changes appearance and is
an experiment, not a silent rewrite of existing tips. These are separate runs,
not controlled thermal statistics. The final implementation retains native solid
geometry and exposes the spacing choice in the creator. The all-tip report contains
the discarded textured-quad experiment for comparison; the isolated native-circle
report describes the final Stamp geometry.

Round Ink performs much better on the same device. Dense particle geometry,
transparent overdraw, growing wet display lists, per-pixel erasing and synchronous
full-resolution completion are distinct costs. The tablet is not simply too weak,
and switching language alone does not remove these costs. Broad Pencil/eraser and
pen-up latency still fail the intended fluid full-canvas experience. Ordered,
bounded asynchronous tile completion and incremental wet coverage are still needed;
there is no all-brush/no-lag acceptance claim or creator certification.

Undo now retains only the opposite state of affected tiles. Current pixels remain
in the layer; undo captures those pixels for redo and swaps the stored state.
Large opposite states use lossless per-tile raw premultiplied-byte compression
when it saves at least half the space; incompressible tiles stay raw. Compression
and decoding currently run synchronously at transaction boundaries, a remaining
latency cost. History counts both stacks dynamically and caps even tiny edits at
256 entries. A first full-canvas stroke no longer retains a duplicate 121 MiB after
image: the tested cases now report NORMAL painting pressure. This does not bound
all transient render/recording allocations or guarantee every incompressible edit
fits the budget.

Brush-library, favorite-tip and studio parameter thumbnails use a fixed white ink
sample on a dark background. Color-wheel changes must not recolor/rasterize those preview collections.
The active paint color still applies to actual canvas strokes.

Optional costs to review with the user (not removed automatically): native
parameter endpoint previews in the brush studio; visible-canvas palette
aggregation after drawing; onion-skin compositing; animation thumbnail refreshes;
periodic save attempts when idle. These provide distinct editing/recovery value
and should be profiled or made optional before removing them.

Video coverage callbacks publish UI state without syncing the process recorder.
Content scans hold one COW cel lease at a time and release ownership on the surface
thread; encoded cels are decoded one tile at a time on the coverage worker.

Pen-smudge ANR diagnostics showed a 10,001 ms input-dispatch timeout on MOVE.
Selected Smudge now coalesces historical/current move samples to the latest
position and performs at most one bounded patch exchange per display frame.
Pointer-up/cancel flushes at most one pending exchange before closing the existing
single undo transaction. Smudge no longer requests unbuffered dispatch. This
bounds queued work independently of the digitizer's sample rate; it intentionally
uses display-frame sampling rather than replaying every historical pen sample.

On iOS, undo and redo exchange the current tile with the retained tile state. A stroke can touch up to 128 distinct layer tiles within the 32 MiB history budget. Repeated samples in the same tile reuse that slot. Swept brushes retain coverage masks only for tiles receiving coverage. Exceeding the limit rolls back the stroke.

iOS composites unmasked affine photos directly into the destination, including small previews. Stroke completion invalidates its touched bounds and autosaves can hard-link immutable photos from the preceding revision.

## Signed emulator interaction checks

A signed upgrade comparison verified that a 450 ms opacity drag changed a dark stroke
from RGB (37, 35, 43) to approximately (211, 211, 212) in both apps. Process CPU
time was 0.49 s on released Android .18 and 0.35 s on the development build with
texture reuse. Six 256 px Direct round strokes used 1.55 s and 1.56 s respectively.
This single run did not expose Flutter SurfaceView presentation timestamps.
[Signed emulator comparison](https://github.com/khonager/TipStroke/actions/runs/46993856147)

The quick-fit probe uses a separate two-finger outward zoom, then a short inward
pinch that would leave the paper enlarged under ordinary zoom. It checks the
changed artwork after zooming and its return to the fitted screenshot before
collecting the Flutter diagnostics overlay's stage timings. The physical S25
and pen comparisons remain open.

On the signed .19 and .20 APKs, the outward zoom changed 26.2% of the sampled
drawing region. After quick-fit, both matched the starting screenshot at the
probe’s intensity threshold. Android animations were disabled on this run. The
same opacity drag used 0.57 and 0.32 CPU seconds respectively, with matching
end colors. Six 256 px Direct strokes used 1.39 and 1.53 CPU seconds. These
workload totals cannot measure input-to-screen delay.
[Signed .19 and .20 comparison](https://github.com/khonager/TipStroke/actions/runs/47003971373)

The signed .20 capacity comparison used 32 strokes, then 32 undo and redo
taps. The sampled Flutter canvas matched its starting pixels after undo and
its painted pixels after redo at every size. The native brush was Ink and the
Flutter brush was Direct round. CPU is the sum across application threads.
Memory is resident PSS sampled after drawing.

| Canvas | Painted layers | Native / Flutter CPU | Native / Flutter memory |
| --- | ---: | ---: | ---: |
| 1024² | 4 | 2.65 / 3.28 s | 100.1 / 137.6 MiB |
| 2048² | 1 | 1.96 / 3.71 s | 117.9 / 139.9 MiB |
| 4096² | 1 | 1.77 / 4.04 s | 143.3 / 156.3 MiB |
| 8192² | 1 | 1.97 / 4.42 s | 134.4 / 173.7 MiB |

[Matched signed .20 workloads](https://github.com/khonager/TipStroke/actions/runs/47001223691)

A later signed-build run verified the canvas darkened during the instrumented
layer-opacity test. On the 60 Hz emulator, Flutter reported p95 build/raster
times of 27.2/15.5 ms across 41 frames for .19 and 4.4/17.8 ms across 39 frames
for .20. In .20, 14 of those 39 frames exceeded 16.7 ms in at least one stage.
Quick-fit restored the baseline screenshot. This run enabled the Android animator
duration setting, but Flutter listens to the transition animation setting.
[Signed gesture comparison](https://github.com/khonager/TipStroke/actions/runs/47012914789)

With transition animation enabled, the same signed builds both took 14 Flutter
frames to fit. The .19 p95 build/raster times were 0.6/17.9 ms. On .20 they were
0.6/18.9 ms, with 8 of 14 frames exceeding the 16.7 ms stage budget. The .20
opacity drag took 4.0/17.9 ms at p95, with 16 of 37 frames over budget. Both
returned to the baseline canvas position. These timings measure Flutter build
and raster stages on the emulator, not physical S25 display presentation.
[Animated pinch and opacity comparison](https://github.com/khonager/TipStroke/actions/runs/47014282261)

## Shared photo frames

Editable frame transforms share their source photo's validated mask descriptors.
In a Linux Flutter microbenchmark, reconstructing 300 poses with 256 descriptors
on the same source took a median 0.61 ms, down from 6.38 ms with the previous
per-frame reconstruction. The benchmark alternated the two implementations for
11 measured iterations after three warmups. It covers in-memory transform and
mask metadata. Document I/O, tile inflation and painting are additional costs.

## Resetting photo colors

Smudge and Color Push share the original image attachment with the other
image tools. An untouched photo has no retouch pixel buffers. Each modified
64 × 64 source patch uses 16 KiB of RGBA data, plus bookkeeping and any
earlier versions retained by Undo. The editor displays the existing canvas
tiles between edits. There is no background restore task.

**Reset image retouching** follows the current photo's edits back through
Undo and reuses the original tile buffers when the entire chain is available.
The reset itself is one undoable edit. With incomplete history, flat photos
at native size or smaller can decode the original once and render only tiles
overlapping edited patches. Rotated, magnified, cropped or warped photos
use the full render if the original tiles are unavailable.

A local Linux Flutter test used a 2048 × 2048 two-color PNG with three short
smudges across the color boundary. Median reset times over five runs after
one warmup were 255 ms for full placement, 0.065 ms with complete history and
63 ms after reopening. These timings cover the document operation only.
Opening the file, painting the screen, autosave and the Undo between runs
were outside the timer. Device performance and image contents will vary.

## New drawing size

The Max one-layer square uses up to two viewport areas of pixels, rounded down to
a square of whole tiles. Android caps the painted layer at one eighth of the heap
class. iOS caps it at the smaller of one third of the resident artwork limit and
1/128 of physical memory. The estimate accommodates normal sparse drawing and
viewport transforms. It does not measure a worst-case full-layer filter or stroke.

## Android emulator comparison for Flutter .19

The signed release trial opened each editor and issued 32 strokes with its default brush
(Ink in the original editor and Direct round in Flutter). The CPU column measures process CPU
time across those strokes. Memory is resident proportional set size after drawing.

| Canvas / painted layers | Native CPU | Flutter CPU | Native memory | Flutter memory |
| --- | ---: | ---: | ---: | ---: |
| 1024 square / 4 | 2.26 s | 3.47 s | 117.4 MiB | 140.9 MiB |
| 2048 square / 1 | 2.26 s | 3.81 s | 139.4 MiB | 143.4 MiB |
| 4096 square / 1 | 1.84 s | 3.85 s | 141.0 MiB | 154.5 MiB |
| 8192 square / 1 | 2.50 s | 4.18 s | 125.3 MiB | 179.7 MiB |

Flutter returned the measured pixels to baseline after 32 undo steps and restored the painted
image after 32 redo steps in all four trials. Native redo also restored the painted image.
At 4K and 8K native undo left 1,041 and 3,694 measured pixels different from baseline.
The runner detected 23 painted native bands at 8K and 32 for Flutter, so the amount of
visible ink also differs. These sparse drawings leave the maximum layer count, maximum
history depth, physical pen latency and Galaxy S25 frame pacing unmeasured.
[Comparison artifacts and workflow](https://github.com/khonager/TipStroke/actions/runs/46989649856)

A fitted 8K square contains 4,096 possible tile positions. The canvas and gallery
preview track the first and last touched column in each tile row. A single painted
tile in one corner produces one candidate during repaint. Undo keeps that position
eligible so the renderer can clear a previously uploaded texture.

## Editable timeline open

A shared storage worker opens and decompresses the referenced paint tiles one file at a time,
then transfers ownership of the resulting map to the editor. Empty sketches skip this worker.
Gallery artwork still opens just the saved frame and shared layers. Editable opens still
materialize the full timeline and validate the tiles before replacing the live document.

With eight 1024-square frames and 512 distinct tile files, the previous reader took a median
122 ms and the single-worker reader took 53 ms in seven alternating, warmed Linux trials.
This measures opening an already saved drawing with a warm filesystem cache. Run
`flutter test tool/timeline_open_benchmark_test.dart` from the repository root to measure
the current implementation and verify every saved tile's marked pixel across all eight frames.

Gallery exports of paint animations can now read cels from one locked generation on disk.
On the eight-frame fixture, the snapshot of the selected frame and the frame being
encoded together reference at most 128 decoded paint tiles (8 MiB). An editable open
references all 512 tiles (32 MiB). These figures exclude the encoder, output buffers
and Dart runtime. Across seven warm Linux runs, the first requested export frame
was ready in a median 9 ms, compared with 63 ms for opening the full editable
document. Reading all eight on demand and checking every tile took a median 28 ms.
Storage regression tests also check that a concurrent save waits for export and that a damaged
cel restarts export from one complete backup generation. Video timelines and
legacy monolithic drawings still use the editable reader.

## Large Direct and Eraser tips

The round brush now visits edge pixels in tile spans. All changes in a span share the
same writable undo tile and invalidate that tile once. The original coverage calculation
still determines each edge pixel. Saved-pixel checks include translucent underlying paint,
pressure changes, selections, undo and redo.

On the Linux Flutter test runner, a 4096-square drawing with twenty pointer updates took
4.32 ms before and 2.51 ms after for a 256 px Direct pen. The 512 px Direct pen took
12.42 ms before and 7.19 ms after. A 512 px eraser over existing ink took 13.34 ms before
and 7.23 ms after. These medians cover stroke processing and exclude display and input delivery.
Reproduce with `flutter test tool/large_brush_benchmark_test.dart --reporter expanded`.

For the built-in Pencil, wide dabs reuse the exact blend result for the same grain
and destination alpha when painting over the same hue. A 128 KiB lookup table exists
only during a qualifying stroke. Changing pressure or pigment alpha invalidates its
entries. On the 4K trial above, 20 updates with a 256 px Pencil went from 76.1 ms
to 45.4 ms, and a 512 px Pencil went from 312.7 ms to 172.3 ms. The latter still
averages 8.6 ms per update before rendering. A separate regression compares every
pixel against the uncached path across changes of pressure, angle and pigment alpha.


### Elliptical brush coverage

Wide elliptical tips intersect each pixel row with the rotated brush footprint before
testing individual pixels. A conservative margin keeps edge coverage and the existing
grain calculation intact. Five tilted Pencil angles match the earlier renderer’s
pixel hashes, including strokes that cross tile and document edges.

On the same Linux runner, alternating the earlier and updated versions gave these
ranges for 20 pointer updates. Each run reports its median after warmup.

| Workload | Previous | Updated |
| --- | ---: | ---: |
| 256 px stock Calligraphy, 1024² canvas | 20.8–25.4 ms | 2.07–2.20 ms |
| 512 px Pencil, 4096² canvas | 152.6–165.8 ms | 133.0–138.5 ms |
| 512 px Smudge over multicolor paint, 4096² canvas | 359.7–362.5 ms | 344.7–352.5 ms |

These timings cover brush processing. Dense 512 px Smudge still averages about
17 ms per update before rendering. Reproduce with
`flutter test tool/large_brush_benchmark_test.dart -r expanded`.


### Opening a drawing with a long progress recording

The shared recorder counts saved frame manifests and tile files on one background
worker when the editor opens. On a Linux runner with a warm filesystem cache, a
recording with 2,000 manifests and 2,000 tile files opened in 36 ms, down from
279 ms. The fixture checks the frame count and total bytes. Run
`flutter test tool/recording_open_benchmark_test.dart -r expanded` to reproduce.

The recorder also accounts for shared paint tiles once across pending frames.
A new version of a tile is charged separately until the older frame finishes
writing. When adding a snapshot would exceed the 128 MiB queue estimate,
one replaceable latest snapshot waits for the queue to drain. One oversized
write is allowed. These copy-on-write references are separate from undo.

The replay writer compresses each step independently and compares identical
encoded tiles on the tile worker, including across sessions. Against 7c5e82c,
the 1024 × 1024 fixtures in `test/progress_storage_test.dart` used 73,596 vs
118,682 bytes for 65 brush steps and 5,351 vs 28,558 bytes for 11 alternating
solid-fill steps. Counts include completed steps and their tiles, excluding
filesystem allocation overhead and the separate working checkpoint. Results
depend on the artwork. Older steps stay readable in place.

The shared editor keeps recorded steps by default. Storage warnings begin at
100 MB (100,000,000 bytes) per drawing and never delete data. Dismissing a
warning defers it until twice the current size. An explicit size cap pauses
capture after the step that crosses it. Shared pixels count once. The existing
128 MiB memory queue can still combine rapid edits. Older recordings with a
`retained.json` index keep their original sequence and append new steps.
Editable export renumbers those steps contiguously for compatibility.
Recordings stopped under former limits resume when enabled.
Missed steps cannot be recovered.

## Dense Smudge with repeated and changing pen contact

On the Linux Flutter test runner, twenty 512 px Smudge updates crossed multicolor
paint on the same 4096 × 4096 canvas. Two alternating runs on the old renderer
took 244–245 ms. The shared renderer with cached round-nib weights took 132–148 ms.
The 256 px case went from 58–59 ms to 32 ms. Changing pressure and moving by
fractional pixels on each update prevented reuse of the footprint. One paired
512 px run for that path took 236 ms before and 213 ms after the change.

The cache retains one buffer of up to 300,000 doubles during the stroke. Weights
are calculated on the second matching contact and discarded when the stroke
ends. Both versions produced the same saved pixels on the three dense fixtures.
A separate test covers translucent paint, empty tiles, the edge of the canvas and
undo/redo. These are brush-processing measurements. Physical S25 presentation
timing and stylus latency still need device measurements.

Duplicating timeline frames shares the existing paint until a stroke changes
it. Undo budgeting counts each allocated paint buffer once and allows 32 bytes
per tile reference for the separate frame maps. A 2048-square regression drawing
with 32 painted tiles duplicates its frame 64 times, undoes all 64 duplications
and redoes them, retaining the original pixels.

### Signed Flutter .20 and .24 on the same Android emulator

Six 250 ms drags with a 256 px Direct round brush on a 1024 px canvas used
1.65 CPU seconds on .20 and 1.52 on .24. A 450 ms opacity drag used 0.33 CPU
seconds on each. Both changed the sampled stroke from RGB (37, 35, 43) to
(211, 210, 212). Both pinches restored the baseline image exactly.

| Interaction | .20 p95 build / raster | .24 p95 build / raster | Frames over 16.7 ms, .20 then .24 |
| --- | --- | --- | --- |
| Pinch to fit | 3.5 / 17.3 ms | 2.8 / 18.9 ms | 6/14 and 8/14 |
| Live layer opacity | 3.8 / 18.4 ms | 12.9 / 17.8 ms | 19/40 and 6/19 |

The opacity sample had fewer over-budget frames and fewer reported frames overall.
Pinch still exceeded the 60 Hz raster budget. Android FrameTimeline yielded
one surface transaction across the opacity samples and none for the pinch.
Those traces cannot establish on-screen cadence or input-to-ink latency on the S25.
[Signed Android comparison](https://github.com/khonager/TipStroke/actions/runs/47014343939)

### Signed Flutter .25 pinch and opacity comparison

On the same 60 Hz emulator, .20 used 4.0 / 22.0 ms at p95 for build and raster
during a quick fit. Six of 14 frames exceeded the 16.7 ms stage budget. The
.25 candidate used 5.4 / 15.3 ms with zero of 14 frames over budget. The
ending image matched the starting fit for both builds. For a live opacity
drag, .20 used 5.0 / 25.4 ms with 34 of 54 frames over budget, and .25 used
6.4 / 18.5 ms with eight of 21 frames over budget. Sampling windows differ.
Six large-brush swipes used 1.86 and 1.85 CPU seconds. The uninstrumented
opacity drags used 0.40 and 0.41 CPU seconds. This .25 comparison includes the
new camera path and single-layer opacity handling. It predates the scheduling
change that pauses hidden layer thumbnails during gestures. S25 input latency
and 120 Hz frame delivery remain unmeasured.
[Signed Android comparison](https://github.com/khonager/TipStroke/actions/runs/47018032502)

The signed release APK repeated the same comparison on another runner. The .20
baseline now had zero of 14 pinch frames over budget (p95 build/raster 3.7/12.6 ms).
The final .25 APK had six of 14 over (3.3/19.1 ms). Both ended at exactly the fitted
image. Across these runs, the pinch result reverses, so they do not establish a
consistent frame-pacing improvement. Opacity had 11 of 25 frames over on .20
(3.2/22.4 ms) and eight of 26 on .25 (3.0/18.8 ms). CPU during the 450 ms drag
was 0.38 and 0.32 seconds. The large-brush trial used 1.69 and 1.72 CPU seconds.
The emulator supplied no presentation timestamps for these gestures.
[Signed release upgrade and gesture checks](https://github.com/khonager/TipStroke/actions/runs/47020109076/job/143959379526)

### Original Android editor and signed Flutter .25

The published APK ran both editors on identical API 35 emulator workloads,
with 32 swipe inputs followed by 32 undo and redo taps. PSS is the process's
proportional share of resident memory after drawing.

| Square canvas and painted layers | Native CPU | Flutter CPU | Native PSS | Flutter PSS |
| --- | --- | --- | --- | --- |
| 1024, 4 layers | 2.20 s | 3.72 s | 91.5 MiB | 144.2 MiB |
| 2048, 1 layer | 2.50 s | 3.85 s | 123.9 MiB | 142.7 MiB |
| 4096, 1 layer | 2.38 s | 3.88 s | 132.7 MiB | 157.7 MiB |
| 8192, 1 layer | 2.27 s | 4.76 s | 130.1 MiB | 181.0 MiB |

Flutter restored the measured pixels exactly after undo and redo in all four
workloads. Native redo restored the measured artwork in each. After 32 native
undos, 1,038 measured pixels remained above baseline at 4K and 3,692 at 8K.
The original Ink and Flutter Direct round brushes produce different marks.
At 8K the native run painted 23 visible bands and saved 160 tiles. Flutter
painted 32 bands and saved 368 tiles. These are finite sparse drawing workloads,
not maximum supported canvas sizes or a like-for-like brush pixel throughput test.
[Release comparison and artifacts](https://github.com/khonager/TipStroke/actions/runs/47020109076)

A further check injected five outward zooms and quick fits and five alternating
opacity drags per signed APK. All five fits per version restored the reference
image, and all drags changed the stroke in the intended direction. The last
displayed fit window reported 12/56 frames over budget on .20 and 17/56 on .25.
The last opacity window reported 44/120 and 52/120 respectively. Timings arrive
asynchronously, so the fit windows cover fewer than the 70 expected animation
frames and the capped opacity windows cover only the latest reported frames.
This repeated run also leaves S25 smoothness open.
[Five gesture comparisons per signed APK](https://github.com/khonager/TipStroke/actions/runs/47022847764)

On the development branch, opacity preparation for a zoomed-in canvas can
search the tiles inside the viewport directly. With two painted layers on an
8K document and four visible tiles, 1,000 lookups on the same Flutter test
runner took a median 30.5 ms before the change and 3.0 ms afterward
(ten batches after two warmups). This measures finding the tiles to prepare.
The cost of compositing overlapping layers and delivering frames during a
slider drag still needs separate measurement. Reproduce the lookup in
`tool/opacity_preview_benchmark_test.dart`.

A slow stylus or a zoomed canvas can deliver many samples inside one document
pixel. Smudge previously copied and scanned the pickup area for those movements,
then discarded their displacement. The shared engine now retains the pickup
point until a pixel has been crossed. On a dense 1K drawing, starting a 512 px
smudge and moving by (0.2, 0.1) took a median 15.0 ms before and 0.002 ms after
in the local Flutter benchmark. The same 12-pixel horizontal drag now produces
identical paint at one or eight evenly spaced samples per pixel. Full moving
512 px smudges over dense paint still take substantially longer.

### Signed Flutter .26 with two overlapping paint layers

The same Android emulator installed the signed .25 and .26 APKs. For each
version it drew an opaque stroke across a partly transparent lower layer,
verified five inward pinches returned the paper to its original fit, and
checked five alternating opacity adjustments against screenshot pixels.
The final low-opacity sample was RGB (175, 175, 178) on both versions.

| Final rolling Flutter diagnostic | .25 | .26 |
| --- | ---: | ---: |
| Quick-fit frames exceeding 16.7 ms in either stage | 21 / 70 | 16 / 70 |
| Quick-fit build / raster p95 (ms) | 2.6 / 17.8 | 2.6 / 17.5 |
| Opacity frames exceeding 16.7 ms in either stage | 46 / 120 | 43 / 120 |
| Opacity build / raster p95 (ms) | 21.0 / 18.1 | 21.0 / 17.5 |

This is one paired emulator run with a 60 Hz display. Frame budgets were
still exceeded on both builds. The opacity diagnostic retains the last 120
reported frames. Galaxy S25 presentation and pen-to-ink latency remain open.

[Signed two-layer comparison](https://github.com/khonager/TipStroke/actions/runs/47030349099)

### Shared compositor during opacity changes in the .27 candidate

The Flutter benchmark changes the opacity of the fourth layer across 16 visible
128-pixel tiles on a 4096-square canvas, including conversion to upload bytes.
Three local runs per version produced the following medians of run medians.
The detailed pattern changes color every pixel. The flat pattern changes
color every 20 pixels. Both retain a partly transparent top layer.

| Input and texture size | Before | Candidate |
| --- | ---: | ---: |
| Detailed, full-size tiles | 6.83 ms | 6.99 ms |
| Detailed, quarter-size tiles | 7.68 ms | 7.73 ms |
| Flat spans, full-size tiles | 6.80 ms | 1.18 ms |
| Flat spans, quarter-size tiles | 8.08 ms | 1.82 ms |

Run `flutter test tool/opacity_preview_benchmark_test.dart --reporter expanded`
in the repository root. Add `--dart-define=TIPSTROKE_OPACITY_RUN_LENGTH=20` for the
flat pattern. The benchmark excludes presentation, input dispatch and GPU
upload. Exact output is checked across changing alpha and color pairs in
`layer_properties_test.dart`.

The signed Android comparison installed `.26` and then the `.27` candidate on
the same 60 Hz emulator. Five quick fits and five alternating opacity drags
were checked against the canvas screenshot on each version. The last rolling
sample on two overlapping paint layers showed the following results.

| Interaction | .26 frames over 16.7 ms | .27 frames over 16.7 ms | .26 build / raster p95 | .27 build / raster p95 |
| --- | ---: | ---: | ---: | ---: |
| Live opacity | 55 / 120 | 11 / 120 | 24.2 / 20.2 ms | 11.5 / 16.6 ms |
| Quick pinch to fit | 5 / 70 | 6 / 70 | 1.6 / 16.9 ms | 3.4 / 16.8 ms |

Both final fits returned to the reference framing. The last low-opacity sample
was RGB (175, 175, 178) on .26 and (176, 176, 179) on .27. These are separate
touch drags. The shared compositor regression uses identical numeric opacity
and compares all pixel channels. S25 and Apple hardware timings remain open.
[Signed Android comparison](https://github.com/khonager/TipStroke/actions/runs/47035750691)

### Uniform ColorDrop layers and animation playback after .27

A five-pass cloud Dart engine check on a blank 1024-square paint layer measured
319 ms per fill before sharing solid tiles and 0.52 ms after the change. The
8192-square case took 4.8 ms with one 128-square paint buffer for all 4096 tile
positions. These timings cover the document operation. They exclude gesture
recognition, screen rendering and writing the project to disk.

The shared editor also reuses a display texture for consecutive identical tiles
within one paint pass. Tests cover independent edits, history, edge padding,
editable reopen and the reveal boundary on a partially transparent layer.
Animation export shares immutable paint between frames while an encoder holds
them, and ordinary timeline playback looks up exposure boundaries by binary
search. Galaxy S25 frame pacing and physical pen latency remain unmeasured.

A cloud fixture saved 120 editable 512-square animation frames, each containing
16 distinct flat-color tiles. On reopening, the 119 inactive frames retained
173,752 bytes of compressed paint. The same tile payloads expanded to
124,780,544 bytes. These figures exclude the current frame, map overhead and
temporary validation buffers. Flat colors compress much better than noisy
paint or photographs.

### Signed .27 release check

The final APK was installed over .26 and exercised with two overlapping painted
layers on the 60 Hz Android emulator. The last rolling sample from the repeated
gesture checks was:

| Gesture | .26 frames over 16.7 ms | .27 frames over 16.7 ms | .26 build / raster p95 | .27 build / raster p95 |
| --- | ---: | ---: | ---: | ---: |
| Live opacity | 57 / 120 | 36 / 120 | 22.9 / 22.5 ms | 12.1 / 20.3 ms |
| Quick fit | 19 / 56 | 5 / 56 | 4.3 / 19.1 ms | 4.4 / 17.1 ms |

The release run and the earlier comparison both show less build time for
opacity. Rendering still misses the emulator frame budget, and the two runs
differ enough that their counts should be reported separately. Android
FrameTimeline did not report presentation timestamps for the brush gesture.
[Signed release check](https://github.com/khonager/TipStroke/actions/runs/47038134040)

### Zoomed-out tile preparation after .28

A compiled Dart benchmark converted 200 tiles of 128 × 128 pixels per sample on
the Linux cloud runner. At a 1:16 overview, median conversion time fell from
6.66 to 3.11 ms for translucent flat paint and from 4.47 to 3.36 ms for a
sparse diagonal brush stroke. The seeded noise sample took 6.81 and 6.50 ms
respectively. The converter checks every pixel before treating a row as one
color. Tests compare all four output channels against a per-pixel reference
from half-size through 1:128. These timings measure texture preparation only.

A second cloud check compared a live layer opacity adjustment on two 4096 × 4096
solid fills. Across five measured changes after two warmups, the median time to
compose all 1,024 tiles fell from 29.4 ms to 1.88 ms. Equal source and backdrop
tiles share their composed pixels until the opacity or artwork changes. The
check verifies the color sum each pass and excludes GPU upload and presentation.

Twelve layer thumbnails on an 8192-square canvas became ready in 406 ms in the
cloud widget harness, compared with 7,073 ms before the shared solid-tile
optimization. Each layer covered all 4,096 tile positions with one flat color.
Each run preserved the same images when the panel reopened. These are harness
times for this fill-heavy fixture. A photo or a textured brush layer generally
has different pixels across its tiles.

### Signed .28 Android comparison

The signed APK ran the same repeated quick-fit and opacity gestures as .27 on
one 60 Hz Android emulator. In the final rolling sample, quick-fit recorded
0 of 56 frames over the 16.7 ms per-stage budget in both versions. Build and
raster p95 were 2.6 and 7.7 ms on .27, and 1.0 and 6.8 ms on .28. The last
opacity sample recorded 10 of 120 over budget on .27 and 7 of 120 on .28.
Both low-opacity screenshots sampled RGB (175, 175, 178), and both final fits
returned to their reference framing. The presentation trace did not expose
app-surface timestamps. Touch-to-display latency remains unmeasured.
[Signed .28 comparison](https://github.com/khonager/TipStroke/actions/runs/47044992834)

Each signed comparison also drew 32 sparse strokes and measured Android process
PSS in MiB. Each cell below shows memory before and after drawing.

| Canvas and painted layers | Native Ink | Flutter Direct round |
| --- | ---: | ---: |
| 1024 square, 4 layers | 78.4 → 101.5 | 122.4 → 135.8 |
| 2048 square, 1 layer | 74.1 → 125.0 | 116.8 → 144.3 |
| 4096 square, 1 layer | 73.1 → 128.6 | 118.3 → 155.9 |
| 8192 square, 1 layer | 67.2 → 132.0 | 120.1 → 180.1 |

Flutter returned all 32 stroke bands to the baseline after undo and restored
all 32 after redo at every size. Native produced 23 visible bands in the 8K
trial and restored all 23 after redo. The brushes produced different coverage,
and neither the layer counts nor the 32 undo taps represent measured limits.
The Flutter 8K drawing used 368 paint tiles. Dense photos and many filled
layers have a different memory profile.

### Signed .29 comparison

The .28 and .29 packages ran consecutively in the same Android 60 Hz emulator job. Each row is the final rolling sample. Times are the 95th percentile in milliseconds. Over-budget counts record a Flutter build or raster stage exceeding 16.7 ms.

| Gesture | .28 build / raster | .29 build / raster | .28 over budget | .29 over budget |
| --- | ---: | ---: | ---: | ---: |
| Pinch to fit | 2.2 / 17.2 | 2.8 / 7.6 | 4 / 58 | 0 / 59 |
| Live layer opacity | 10.4 / 17.4 | 10.2 / 17.5 | 11 / 120 | 14 / 120 |

Both versions returned to the reference framing and produced RGB (175, 175, 178) at low opacity. This run showed smoother fit timing and no improvement in live opacity. Earlier runs of .28 varied. The presentation trace again supplied no app-surface timestamps. Physical S25 high-refresh frame delivery and input-to-display latency are still open.
[Signed .29 comparison](https://github.com/khonager/TipStroke/actions/runs/47049155938)

On the development branch a single normal layer retains its raw textures throughout an opacity drag, including with the timeline open on a lone frame. In a Linux Flutter test, 120 opacity updates to a fully painted 8K single layer took a median 5.14 ms total on .30 and 0.33 ms after skipping redundant tile invalidation. The benchmark times only updating the document. It excludes drawing the slider, GPU rasterization and display presentation. A separate screen test checks the displayed color after each adjustment. Run `flutter test tool/opacity_preview_benchmark_test.dart --plain-name '120 single-layer'` from the repository root.

### Signed .30 comparison

The final rolling samples from the same 60 Hz Android emulator are below. Counts include frames where either the Flutter build or raster stage took over 16.7 ms.

| Gesture | .29 build / raster p95 (ms) | .30 build / raster p95 (ms) | .29 over budget | .30 over budget |
| --- | ---: | ---: | ---: | ---: |
| Pinch to fit | 2.5 / 15.0 | 3.1 / 17.1 | 2 / 54 | 6 / 58 |
| Live layer opacity | 12.7 / 17.8 | 12.2 / 19.9 | 15 / 120 | 21 / 120 |

Both packages restored the reference framing. Both faded the stroke, with different final sampled colors, RGB (175, 175, 178) and (189, 189, 191). The run did not capture the slider's numeric endpoints. Process CPU time for six synthetic 256 px brush swipes was 1.52 s and 1.47 s respectively. Neither trace contained app presentation timestamps. The repeated .29 baseline also varied between runs. This comparison still leaves physical S25 frame delivery and pen latency open.
[Signed .30 comparison](https://github.com/khonager/TipStroke/actions/runs/47053204080)

### Smudging over dense opaque paint

The shared raster engine can blend two opaque colors using a 16-bit interpolation weight. If truncation could affect how any channel rounds, it uses the previous premultiplied calculation. Translucent pixels keep the existing calculation. A separate differential check compared 16,973,568 opaque mixtures against the previous formula, including samples on either side of channel rounding boundaries. All matched.

Three alternating runs compared .31 with this change on the same Linux Flutter runner. Values below are the median of the three run medians for the complete stroke of 20 input updates. The 4K document contains dense multicolored paint in the stroke area.

| Diameter and contact | .31 | Revised |
| --- | ---: | ---: |
| 256 px fixed | 33.4 ms | 21.4 ms |
| 512 px fixed | 143.9 ms | 84.1 ms |
| 512 px changing pressure and position | 226.6 ms | 178.8 ms |

All three stroke outputs retained their reference pixel digests. These measurements cover CPU processing, including stroke start and commit. S25 and Apple Pencil input-to-display latency are still unmeasured. To repeat, run `flutter test tool/large_brush_benchmark_test.dart --plain-name 'large smudge over fully painted'` in the repository root.

### Signed Android two-layer gestures, .30 and .31

Both builds ran the same gestures on a 60 Hz Android virtual device. Times are the final rolling 95th percentiles. The late-frame count uses a 16.7 ms budget.

| Gesture | Build | Build p95 | Raster p95 | Late frames |
| --- | --- | ---: | ---: | ---: |
| Pinch to fit | .30 | 2.4 ms | 17.2 ms | 12 / 56 |
| Pinch to fit | .31 | 3.1 ms | 18.0 ms | 11 / 56 |
| Two-layer opacity | .30 | 10.0 ms | 17.7 ms | 11 / 120 |
| Two-layer opacity | .31 | 14.2 ms | 19.6 ms | 18 / 120 |

Both builds restored the original framing and rendered the expected final opacity. The single-layer optimization did not improve this two-layer comparison. Neither build consistently met the frame budget. Physical S25 input-to-display latency remains unmeasured. [Signed Android comparison](https://github.com/khonager/TipStroke/actions/runs/47062928942)

The next development change reuses the 256 source-alpha values when paint falls on transparent pixels within overlapping tiles. Normal compositing uses the shared source-over calculation with the layer's already validated opacity. Two alternating Linux runs measured the CPU cost of one slider update across 16 overlapping tiles in a 512 × 512 drawing. The median fell from 7.3–7.5 ms to 2.5 ms when seven eighths of the lower layer was clear, and from 13.9–14.4 ms to 11.0–11.9 ms when both layers were densely painted. Both runs retained the earlier checksums. These timings exclude texture uploads, GPU rendering and input delivery. Repeat with `flutter test tool/opacity_preview_benchmark_test.dart --plain-name 'two-layer opacity over clear and painted pixels'`.

The signed .31/.32 repeat used the same two overlapping paint layers. Quick-fit restored the original framing and the last rolling window had 9/56 late Flutter frames on .31 versus 0/56 on .32 (raster p95 18.0 versus 12.1 ms). The opacity drag still exceeded the 16.7 ms budget on 31/120 versus 33/120 frames (raster p95 23.3 versus 19.6 ms). Both rendered the same 16% endpoint. Android FrameTimeline did not return presentation data. The newer overlapping-layer CPU optimization is on the development branch and was not in .32. [Signed trials](https://github.com/khonager/TipStroke/actions/runs/47070658517)

### Reusing overlapping paint during an opacity drag

On an opaque background with two normal paint layers, the shared display renderer can prepare each overlapping tile with the top layer at 0% and 100%. Moving the top layer's slider then draws those textures at the requested mix. Filtering both endpoints before drawing also preserves subpixel coverage in a fitted view. This transient cache prepares at most two pairs per paint and retains at most 64 pairs (8 MiB at full resolution). Finishing or cancelling the drag releases it. Other blends, translucent paper, masks and media keep the ordinary compositor. Saved artwork and undo use the document compositor.

Two alternating Linux widget-test runs per revision sent 128 pointer moves through the actual Layers slider over a 512 × 512 drawing with 16 overlapping, partially transparent tiles. After 20 warm-up moves, the prior renderer uploaded 2,000 textures per run and the revised renderer uploaded zero. The median wall time per move, calculated from eight 32-move batches, fell from 24.1 to 7.2 ms. The harness waited for pending image decodes. These times measure a cloud widget interaction, not display presentation or S25 input latency. At three intermediate opacities, sampled overview pixels differed from the committed render by at most two levels per 8-bit channel, including intermediate alpha rounding. Run `flutter test tool/opacity_drag_benchmark_test.dart -r expanded` from the repository root.

The same preview now covers the bottom, middle and top of a stack of normal paint layers, including hidden rows. Changing which layer is adjusted invalidates the endpoints. With six densely painted layers, two runs dragging the middle slider over the same 16 tiles recorded 2,000 uploads per run before reuse and zero after warm-up with reuse. Eight batches of 32 pointer moves had median times of 38.8 and 7.7 ms per move, respectively. A four-layer display regression compares reduced-resolution previews to committed artwork when adjusting each visible layer. To run the six-layer case, add `--dart-define=TIPSTROKE_BENCHMARK_LAYERS=6` to the slider benchmark.

### Textured brush library saves

Changing brushes or finishing a size adjustment saves the shared brush preferences. The editor snapshots the settings and reuses the encoded shape and grain for unchanged textures. A worker encodes the JSON and writes it atomically. Saves targeting the same file finish in request order, including across editor instances. Reopening waits for outstanding saves before a worker reads the library and decodes its textures.

The cloud Flutter benchmark uses 24 custom brushes with separate 128 × 128 shape and grain masks, adjusts one brush 15 times, and measures the time until the save call returns. Median caller time fell from 9.48 ms to 0.65 ms on the same runner. The benchmark waits for the file write between samples and excludes that wait from caller time. Run `flutter test tool/brush_preferences_benchmark_test.dart` in the repository root.

Duplicating a saved animation frame, a video cel or a layer keeps untouched compressed paint shared until an edit needs its pixels. The duplicate keeps its own tile map. The layer and frame regression checks that writing to the copy preserves both the original layer and the previous frame.

The full-resolution filter and colorize workers receive snapshots of compressed saved cels. Checking whether the result still matches the open drawing compares tile identities without decompressing the source again. A regression edits the cel during filtering and checks that the obsolete result is discarded.

Bounded filter previews sample each touched source tile once and yield between tiles after roughly 2 ms of sampling work. A saved cel decodes through a temporary snapshot that releases its tile after sampling. Closing the filter dialog cancels the remaining sampling work.

### Cold layer-opacity drags

The signed Android emulator compared .32 and .33 on the same two-layer 1024² drawing. In the last 120 sampled opacity frames, p95 build time went from 15.4 to 8.0 ms and p95 raster time from 23.3 to 24.0 ms. Frames with either stage over the 16.7 ms budget increased from 70 to 92. The quick-fit gesture restored the same viewport in every trial. FrameTimeline supplied no presentation samples on that emulator. These measurements leave S25 fluidity open. [Signed comparison](https://github.com/khonager/TipStroke/actions/runs/47082223803)

The next implementation starts preparing visible overlapping opacity textures while Layers is open. It starts after the panel transition and prepares at most one pair per frame. For a normal paint stack on opaque paper, preparation includes visible overlap with layers above the selected layer as well as below it. A two-tile regression selects the bottom row and checks that only its one overlapping tile receives both textures. Closing the panel or receiving a memory warning releases those textures. In the 512² widget trial with 16 overlapping tiles and time to locate the slider, the first 20 slider moves went from 72 texture uploads to zero. A signed-device comparison is needed to evaluate frame times.


The .33 signed comparison painted 32 bands with native Ink and Flutter Direct round. Android process memory after the drawing workload and process CPU during drawing were as follows. The brushes produce different marks. These trials measure the cost of the two editor workflows and do not establish maximum canvas or history capacity. [Signed Android run](https://github.com/khonager/TipStroke/actions/runs/47082223803)

| Canvas | Painted layers | Native / Flutter memory (MiB PSS) | Native / Flutter CPU (s) |
| --- | ---: | ---: | ---: |
| 1024² | 4 | 98.0 / 143.2 | 2.46 / 3.69 |
| 2048² | 1 | 125.1 / 141.3 | 2.19 / 3.68 |
| 4096² | 1 | 138.6 / 158.4 | 1.91 / 4.32 |
| 8192² | 1 | 124.7 / 178.8 | 2.50 / 5.14 |

Flutter restored all 32 sampled bands after redo at each size. On native at 8192² the screenshot check detected paint in 23 bands, two of which returned to baseline during the 32 undo taps. Redo restored the painted appearance of all 23. Both undo and redo controls accepted the 32 taps.


## Twenty-minute 1080p animation export

Both cloud hosts exported 28,800 frames at 24 fps and reopened the MP4 to check its duration, dimensions and the position of a held photo across a transform key.

| Host | Export and verification | Starting process RSS | Sampled peak RSS | MP4 size |
| --- | ---: | ---: | ---: | ---: |
| Android emulator | 38 min 30 s | 250 MiB | 273 MiB | 28.9 MiB |
| iPhone simulator | 9 min 6 s | 507 MiB | 1.18 GiB | 7.0 MiB |

The fixture measures long holds and a pose change. Sustained drawing changes, multiple moving source videos and physical-device memory pressure remain separate tests. [Mobile export trial](https://github.com/khonager/TipStroke/actions/runs/47130302815)

Gallery animation export keeps a lookup of decoded tile files for the current drawing so consecutive cels can share unchanged paint. Visiting an unrelated cel drops the previous filenames from that lookup. A regression retains the earlier cel, revisits it after another drawing, and checks that its pixels reload correctly. The timeline manifest still scales with project length.

## Changing paint over two video layers

A one-second 256 × 256 scene uses two MP4 sources sampled at different times. The upper clip moves beneath a paint layer with 24 distinct cels. The gallery exporter reopened the saved project and encoded 24 frames. Both hosts decoded three positions from the output and verified the background, moving clip and pen mark.

| Cloud host | MP4 export | Starting RSS | Sampled peak RSS |
| --- | ---: | ---: | ---: |
| Android emulator | 5.28 s | 268.5 MiB | 277.8 MiB |
| iPhone simulator | 1.99 s | 481.3 MiB | 538.8 MiB |

Timing covers export. Memory samples were taken as frames were written. Sustained interactive playback and long-scene memory on physical hardware remain open. [Mobile run](https://github.com/khonager/TipStroke/actions/runs/47221645203)

## Wide Jetpack Round on a 2816 px square

With opaque solid round ink, the shared brush engine fills fully covered
scanline spans within existing 128 px tiles. The boundary uses the brush's
original coverage calculation. A regression compares every pixel against the
per-pixel path on a full-sheet selection across overlapping colors, partial
tiles, cancellation, undo and redo.

Linux Flutter 3.50.1 test runner, stroke start, 20 six-pixel moves and commit,
six measured repetitions after warmup. The figures are milliseconds for the
whole stroke. The baseline uses development commit `283580e8`.

| Brush diameter | Baseline | Tile spans |
| --- | ---: | ---: |
| 256 px | 15.4 | 9.0 |
| 512 px | 44.6 | 16.0 |
| 1032 px | 182.2 | 41.2 |

Run `flutter test tool/large_brush_benchmark_test.dart --plain-name 'wide Jetpack Round across tile boundaries'`
in the repository root. On the Xiaomi Pad 6 with Flutter .44, three 700 ms
ADB stylus swipes at 1032 px yielded SurfaceFlinger p95 presentation gaps of
55.7, 62.6 and 76.5 ms. The display period was 6.94 ms. These measurements
include presentation and exclude physical pen sensing.

On the same Pad 6, the local arm64 release build with the tile span change
produced p95 presentation gaps of 34.8, 28.0 and 34.7 ms. Both Flutter builds
used the 2816 px square, 63% fitted zoom, 1032 px Jetpack Round and the same
700 ms ADB swipe coordinates. Each used its own test drawing. This trial
measures app frame delivery during repeated strokes over paint. Physical pen
latency and a matched Kotlin front-buffer measurement remain open.

For consecutive opaque round ink dabs, the rasterizer skips the intersection
of their fully covered scanline interiors. A different pigment, a new stroke,
or any intervening tile mutation invalidates the remembered coverage. The rim
still uses the original antialiasing and sparse tile writes.

### Matched Pad 6 strokes on blank paper, 10 December 2026

Both editors opened the same 2816 px square at 63% zoom. For each diameter, three 700 ms horizontal Jetpack Round strokes received 101 injected stylus samples at full pressure. Undo returned the sheet to blank after each trial. A 1440 × 900 Android screen recording captured each sweep. We counted successive frames where the leading edge moved more than one encoded pixel along the centerline. The last two columns give the median of the three within-trial 95th-percentile gaps between advances. The recording measures displayed movement. Sensor latency and pen-to-glass delay require physical checks.

| Diameter | Kotlin advances | Earlier Flutter advances | Flutter at 4ec70e51 | Kotlin gap | Flutter gap |
| --- | --- | --- | --- | --- | --- |
| 32 px | 41–44 | 60–66 | 62–67 | 18.9 ms | 13.3 ms |
| 256 px | 39–43 | 59–64 | 59–64 | 22.5 ms | 14.3 ms |
| 512 px | 36–42 | 58–60 | 57–71 | 20.8 ms | 15.8 ms |
| 1032 px | 37–41 | 2–3 | 53–59 | 21.7 ms | 15.3 ms |

For brush appearance, five 32 px strokes followed the same curve as pressure rose from 0.1 to 1 and tilt rose from upright to 1.25 radians. From top to bottom the brushes are Ink, Pencil, Airbrush, Hard airbrush and Jetpack Round. Each pair shows Kotlin on the left and Flutter on the right. The revised Hard airbrush retains translucency. The Flutter Pencil still darkens abruptly in the broad tilted section. The soft airbrush has a narrower visible footprint and Jetpack Round a finer start. [Original marks](performance/pad6/brushes-before.png) · [Revised marks](performance/pad6/brushes-after.png) · [Tip choosers](performance/pad6/tip-choosers.png)

On the Galaxy S25 a disposable 2048 px drawing retained its stroke through Undo, Redo and gallery reopen in portrait. In landscape the layer palette added and selected a second paint layer. A 700 ms injected 10 px Direct round sweep captured at 1170 × 540 produced 39 visible advances, with an 18.7 ms 95th-percentile gap in one recording. The phone returned to its original portrait rotation lock.

Stock Ink has its own pressure and speed curves. On a new 2816 px Pad 6 drawing, the 1032 px stock Ink sweep showed a single visible advance at both full pressure and 70% pressure before optimization. The renderer now fills opaque interiors in spans and caches source-over blends for constant-pressure interiors over the same pigment. Mixed colors, edges and Undo are compared against the per-pixel path.

A continuous 2000 px hover sweep on blank paper retained both side edges on the Pad 6, but the darker band was often light grey in the half-resolution recording. Wide circles now gain a thicker contrasting band as their screen radius grows from 256 to 512 physical pixels. The centerline stays at the selected brush diameter.

On the same Pad 6, the 1032 px stock Ink release candidate showed 56 advances at full pressure (21.3 ms p95 gap) and 42 at 70% pressure (28.9 ms), one 700 ms sweep each. For the 2000 px hover check the pen moved horizontally through 358 physical pixels in 1.43 seconds. At both intersections with the horizontal centerline, the 95th-percentile luminance of the darkest rim pixel fell from 183/179 to 36/38 on a white field (0 is black, 255 is white). Both runs retained a detectable rim on every sampled frame. The captured improvement is in contrast during motion.

The Pad 6 also imported a 1024 × 1024 editable package from Downloads with 48 painted cels at 24 fps. Each cel moves an opaque vertical mark to a known horizontal position. During 14 seconds of steady playback, screen recording captured 336 distinct updates (23.96/s). The median interval was 42.0 ms, p95 was 53.0 ms and the longest was 62.4 ms. This case exercises raster playback with the timeline visible.

Linked-color paint uploads derive premultiplied texture samples directly from tile coverage and the layer RGB. Overlapping layers apply the linked RGB in the compositing pass. The display paths avoid a separate full-tile recolor before each upload or blend.

### Eraser spans

On unrestricted paint, erasers skip empty runs and update a touched tile once per changed scanline span. Solid round erasers clear the interior in runs and evaluate the antialiased edge separately. Photo masks record those runs even over transparent pixels. Reference layers, linked paint and constrained coverage retain their per-pixel rules.

## Tilt shader and Sketch pencil on mixed colors

The two built-in graphite tips reuse 256 source alpha values for constant
pressure and pigment. For wider contacts, a 4,096-entry table also checks
the entire destination pixel before reusing a blend. A collision recomputes
the pixel. The stroke owns at most 34 KiB of lookup arrays, down from
128 KiB for the previous wide-contact cache. Edge pixels still evaluate
the rotated ellipse. The library Pencil has its own coverage model.

Run `flutter test tool/graphite_benchmark_test.dart -r expanded`. This local
Linux Flutter debug comparison against `cf2521fa` uses a 1024 × 768 canvas,
a tilted sweep with changing pressure and alternating pigments, a separate
16 px warm-up run for each tip and four measured passes of 12 frames each.
Each frame includes two input samples. The benchmark completes every sweep
without the phone test's 750 ms timeout. All eight final checksums matched.

| Diameter | Tilt shader p95 before → after | Sketch pencil p95 before → after |
| --- | --- | --- |
| 16 px | 21.03 → 10.62 ms | 11.70 → 4.15 ms |
| 96 px | 70.18 → 34.50 ms | 31.19 → 14.61 ms |
| 512 px | 286.99 → 109.07 ms | 114.89 → 43.98 ms |
| 65536 px | 165.22 → 15.87 ms | 150.06 → 21.41 ms |

At maximum size the same grain covers nearly the whole canvas repeatedly,
which favors reuse. Moving partial coverage at 512 px remains expensive.
Repeat Stress v2.2 in Android release mode on the S25 to measure device impact.

## Soft brush sweeps over alternating colors

The shared painter clips airbrush work that would round to zero for radii of
64 px or larger. Inside the solid part of a wide tip it skips the square root.
Jetpack Soft uses squared distance for Gaussian buildup and still computes
the edge at full precision. Smaller airbrush contacts keep the original
distance and blending calculation. A trial applying the changes at every
radius increased p95 for both 96 px airbrushes.

Run `flutter test tool/spray_benchmark_test.dart -r expanded` and add
`--dart-define=REPEAT_96=true` to repeat the smaller size. Linux Flutter
debug p95 in ms compared with `924982ac` follows. The test warms each brush,
then draws four alternating passes on 1024 × 768 and times the last three
at two points per frame. The 96 px result is the median of three p95s.
The 512 px result is one full sweep trial without the phone timeout.
The final checksums matched at both sizes for all four brushes.

| Brush | 96 px before → after | 512 px before → after |
| --- | --- | --- |
| Jetpack Soft | 103.72 → 69.36 | 528.19 → 346.58 |
| Airbrush | 12.86 → 14.82 | 81.40 → 65.74 |
| Hard airbrush | 7.14 → 7.51 | 30.10 → 26.48 |
| Vellum | 14.25 → 15.16 | 85.85 → 68.80 |

Device impact remains open. Jetpack Soft still has to build up overlapping
particles. Check the S25 release sweep at 96 px before considering any
change to particle spacing or brush appearance.
