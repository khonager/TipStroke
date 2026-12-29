# Architecture

## Shared editor

The repository root is a Flutter application. [lib/main.dart](../lib/main.dart) opens the gallery and editor. Run `flutter run` from the root with Flutter 3.50.1. The Linux runner uses GTK. Android and iOS supply stylus, storage, media and system integration through [plugins](../plugins).

The Android app uses Flutter’s Gradle plugin directly. It compiles the historical replay reader, bounded diagnostics and common Kotlin sources from `legacy/core`. The original native editor and its C++ eraser are isolated in the separate legacy Gradle build. On iOS the Runner scheme builds the TipStroke product, registers plugins through CocoaPods and uses the legacy Apple framework for old documents. [Platform boundaries](MULTIPLATFORM.md)

### Drawing backgrounds

Layers and Canvas settings open the same artist picker on a private color draft. Apply swaps tint, opacity and material in one undo command. Only the editor paints transparency checks behind the clipped result, after background-aware blend tiles have replaced the backdrop.

SketchStore and editable `.tipstroke` manifests carry an optional `paperSurface` name alongside `backgroundColor` and `backgroundOpacity`. Missing or unknown surfaces use solid color with the original alpha. The compact Sketch codec carries the optional name in its first metadata record, preserving the existing binary header. Transparent paper has zero effective alpha.

Each [material](../lib/paper_surface.dart) defines a periodic 128 × 128 channel offset field in document coordinates. The editor and surface samples draw visible repeats in one atlas batch. Each cached texture wraps the grain into a three-pixel margin. One pixel overlaps the next repeat, one supplies the linear filter and one keeps sampling away from the outer image boundary. Overlaps replace pixels so translucent material keeps its original alpha. CPU sampling, compositing, previews and exports use the same offsets, including sparse regions with no paint tiles. The pattern is part of the drawing format. Preserve existing algorithms when adding new materials.

## Historical native architecture

The hosts launch Flutter directly. The following sections describe the editors that produced the legacy formats. The app keeps the format readers and replay renderers for upgrades.

`:core` is platform-neutral Kotlin. It owns `Document`, `CanvasSpec`, the sealed `Layer` contract, `RasterLayer`, non-destructive `ImageLayer` metadata, versioned `BrushPreset`, colors, transform/tile math, samples, renderer contracts, and bounded undo history. It contains no Android or Ink types.

`:drawing-android` owns the hot path. `DrawingSurface` routes raw `MotionEvent`s, native wet rendering shows the active stroke, `RasterCanvasView` composites the ordered runtime layer stack, and each paint layer's `TileStore` allocates/rasterizes only dirty 256×256 premultiplied ARGB tiles. Pencil and Ink use TipStroke custom families from Jetpack Ink 1.1's experimental API; their wet and final renderers share the same texture store and family. Airbrush uses native raster coverage with a bounded viewport-resolution wet mask and a separate permanent tile commit; broad soft coverage uses bounded mask sampling (see `BRUSH_ENGINE.md`). Eraser gestures batch new segments once per display frame into affected raster tiles inside a cancellable transaction so lower layers are revealed immediately. Image erase masks reuse the same sparse tile and bounded-history machinery in original image coordinates.

`:app` owns Android lifecycle and normal UI. Compose is used for controls, but no stylus sample enters Compose state.

`:core` is now a Kotlin Multiplatform module: Android consumes its JVM variant; iOS device and simulator targets compile the same common models, geometry, brush math, and timeline logic. `:shared-ui` owns portable Compose controls (color picker, precision sliders, brush settings and the blend-mode picker); the native Android and iOS editors share slider behavior. See [Multiplatform migration](MULTIPLATFORM.md) for current integration and remaining parity work.

The tablet emulator runs the production Android UI, persistence, layers and selection flows on Linux. Physical Android hardware remains required for authoritative latency, palm-rejection, pressure/tilt, and OEM stylus validation.

Selections are transient platform-neutral polygons. Rectangle selection is the four-point case and freehand lasso retains its sampled boundary. Moving selected raster content reads only intersecting source-tile snapshots, clears the polygon from those tiles, composites it into intersecting destination tiles, and records the combined before/after set as one bounded undo transaction. It never copies a full layer or canvas.

The app shell owns three destinations: local gallery, editor, and settings. `DrawingLibrary` and `ProjectPersistence` live in `:drawing-android` because decoding/encoding tiles and imported assets requires Android bitmap/content-resolver types. Gallery order and stacks are stored in a separate root `gallery.json`; stack operations never move or rewrite project directories. The Compose gallery supplies long-press drag hit-testing, edge auto-scroll, stack previews, and stack management. Gesture choices remain platform-neutral values in `:core` and are persisted by the app with local preferences.

The editor's Compose layer panel supports long-press dragging. Rows stay stationary during targeting. The name/control side selects the nearest legal insertion boundary, shown by a blue line and explicit above/below label; release uses that same anchor and direction. The thumbnail column is reserved for grouping: releasing inside an artwork preview groups the two layers or adds the dragged layer to the target's group, while gaps and ineligible previews do nothing. Group IDs organize contiguous layers in the flat back-to-front painter stack. They do not change blending, allocate tiles, or add a separate compositing pass. The panel shows group boundaries and an Ungroup action. Leaving a group dissolves it when fewer than two members remain. The panel lists front-to-back, while the painter stack is back-to-front: an above-target drop therefore passes `afterTarget = true` to the native stack. The native compositor still reads the ordered layers directly, and drag hit-testing never enters the drawing input path.

## Stroke pipeline

```text
MotionEvent
  ├─ capture pressure, tilt, orientation, button, pointer ID and time
  ├─ Jetpack Ink 1.1 InProgressStrokesView (immediate wet stroke)
  └─ domain StrokeSample list in document coordinates
          ↓ pen up / Ink completion callback
      calculate stroke bounds
          ↓
      intersect sparse 256 px tiles
          ↓
      snapshot only affected tiles for undo
          ↓
      rasterize only those tiles
          ↓
      invalidate permanent raster view
          ↓ same UI-thread callback
      remove finished wet Ink stroke
```

The callback rasterizes with the same brush family/texture store, invalidates the raster view, and removes Ink’s finished stroke in the same UI-thread run loop to avoid a gap or double-opacity frame. Ink `Stroke` objects are not stored as document truth. Experimental Ink types remain behind `TipStrokeInkBrushes`; `:core` only sees versioned TipStroke presets and samples.

`BrushVisualHarness` creates deterministic pressure/tilt reference strokes from the production families. Its connected-device instrumentation test renders them through `CanvasStrokeRenderer`, asserts non-empty/contrasting final pixels, and exports review PNGs through Android Test Storage. This tests the native alpha implementation that Robolectric cannot load.

## Image layers

An image layer keeps its persisted Android document URI and original pixel dimensions as authoritative source data. Center, scale, rotation, visibility, opacity, and a sparse alpha-removal mask are separate metadata. Direct canvas gestures update only transform metadata: drag moves, pinch resizes, and twist rotates. Eraser samples are inverse-transformed into original image coordinates and added to the mask. Rendering applies that mask while compositing the immutable decoded source; changing scale or erasing never writes into the source bitmap. Returning to 100% therefore returns to the original source resolution rather than enlarging an already-downsampled intermediate.

Image decoding runs on a dedicated background executor. Dimension probing occurs once at import. The current milestone caches a full decoded bitmap per imported image, so very large or numerous images may still encounter device memory limits; tiled image pyramids are a future optimization and do not require a project-format change.

## Animation

Animation is optional per drawing. A timeline frame is a time slot with a stable frame ID and an exposure count; it is not a layer. The ordered layer stack keeps stable layer IDs across time. Each raster layer can be shared across every frame or have a sparse `TileStore` cel keyed by frame ID. Each image layer keeps one original asset and mask, with per-frame transform metadata when animated. Switching frames installs the active cel in `LayerStack`; the native raster view composites shared layers, neighboring onion cels, and the active cel without routing samples through Compose.

Duplicate Frame copies only allocated cel tiles so edits to the new frame are independent. Hold changes exposure metadata without copying artwork. The selected paint cel or selection can be copied or moved to a new layer in the current frame. A shared layer can be converted to an animated cel and back from the timeline menu. The timeline normally occupies one compact strip; its editing controls open only on demand.

The Android timeline shows small composites of each visible frame, including shared layers and the canvas background. Rendering a preview reads the frame's sparse cels without installing them in the live canvas. Previews refresh after artwork/layer changes; playback and frame selection reuse them. The strip supports long-press drag reordering, a direct Duplicate action, and an exposure-aware scrubber. Scrubbing selects the frame at the requested timeline tick and pauses playback. FPS is entered as an integer from 1 to 60 in Playback options.

Image motion recording samples native touch transforms and writes interpolated transforms into the chosen frame range. A shared image is converted to an animated layer when recording begins. Live drawing recording starts a new raster layer, runs the timeline at the document FPS, adds frames while time passes, and continues across strokes until stopped. Only the new drawing layer's allocated sparse tiles carry forward into the next frame. Each completed native stroke progressively appears in cels according to its captured timestamps. Jetpack Ink remains the wet renderer; sparse raster cels are the permanent artwork. Image motion retains `FIT_RANGE` and `REAL_TIME` timing. Ordinary playback uses the timeline exposure counts and loop, ping-pong, or once mode.

Animation export renders one frame at a time through the same layer compositor. MP4 uses Android `MediaCodec` and `MediaMuxer`, GIF uses indexed frames, and a PNG sequence is a ZIP with a `timing.json` file. Rendering and encoding run on the project executor, outside the input path. Export destinations are truncated before writing. GIF LZW code widths follow decoder dictionary timing, including the terminal code. MP4 input images transfer ownership through queueInputBuffer, an explicit end timestamp preserves the final frame duration (including single-frame clips), and muxer finalization errors propagate instead of being reported as successful exports.

## Replaceable seams

`StrokeRasterizer`, `LiveStrokeRenderer`, and `LayerCompositor` express responsibilities without platform types. A profiled future renderer can replace Android Canvas tiles without changing document APIs. The sealed `Layer` interface permits real future `VectorLayer`/`GroupLayer` implementations without pretending they exist today.

## Threading

The native input/wet-ink path runs directly on the UI thread. Current tile commit also runs there for deterministic handoff. Save/export briefly snapshots immutable copies of allocated tiles on the UI thread, then all JSON, image copying, PNG encoding, compositing, and destination I/O runs on a single background project executor. Atomic directory replacement ensures the prior complete revision survives a failed save.

## Editor lifecycle and local diagnostics

The activity saves the current screen and stable document identity in its instance-state bundle. A restored editor always loads that document; it must never substitute an empty canvas for a missing or unreadable project. A new editor resolves project existence on the serial project executor, after any saves queued by an earlier activity. It creates and commits an initial empty project only when no project directory exists, then loads it before enabling native input. Once opened, its navigation state is marked as existing.

This fixes a longstanding data-loss path introduced with the original gallery/layer support (`4ac6eb1`): the `existing=false` creation flag survived activity recreation, so the native-view factory configured a blank canvas even after the drawing had been saved. Subsequent autosaves could replace the saved artwork. This path predates both drawing-process recording and gallery transfer. Without a diagnostic report from an affected device, the exact event that caused its activity to be recreated cannot be determined.

Backgrounding captures and queues the current artwork even if a periodic save is still running. It must not discard the request or defer snapshot capture until a main-thread completion callback, since a replacement activity may already be loading by then. Save completion is counted across outstanding requests. Failures reach both the editor message and local diagnostics; failed/opening native surfaces reject saves. Android can still kill a process before an asynchronous save commits: only the last completed revision is guaranteed, not edits still in memory.

`TipStrokeApplication` installs an uncaught-exception handler that writes the latest crash before delegating to Android's previous handler. Routine lifecycle, memory-trim, and project open/save events use a separate bounded background queue, with two 128 KiB log files and a separate 64 KiB latest-crash file under app-private `diagnostics/`. Crash-path writes are synchronous because the process is terminating; drawing input never writes diagnostic files. On Android 11+, startup also records the last five available Android process-exit reasons, which can identify native crashes, ANRs, or memory reclamation that never invoke a Java exception handler. Android 10 still records Java crashes and routine events. Recording is best effort if storage or memory is exhausted.

Gallery **Settings → Troubleshooting → Crash and debug log** shows the retained report with Refresh, Copy log, and Clear log actions. Nothing is uploaded automatically. Clearing removes local reports; Android's own exit history may appear again at the next launch.

## Drawing-process replay (first version)

Drawing process is separate from animation. New Android canvases automatically record native raster transactions. Existing raster-only drawings without a recording start with their current tiles as a baseline; earlier history cannot be recovered. `ProcessRecorder` receives committed commands from `TileStore`, retains complete immutable brush settings and sample data, and compresses actions on a dedicated serial encoding worker. It does not produce video during drawing. Pencil preserves the actual incremental overlay commands and segment boundaries; pixel tools preserve completed commands; the shared-region Airbrush painter records exact tile patches; erasing preserves incremental segments. Ink preserves finalized native input batches, noise seed, static-brush phase marker, brush color/size/epsilon and a pinned native dependency identifier. Undo/redo, smudge, moved selections, and other unsupported raster transactions use exact changed-tile PNG patches. Layer order, visibility, opacity, and background changes are metadata actions. New nonempty raster layers receive a baseline once.

`ProcessReplay` reconstructs independent sparse tiles using frozen v1 painters, brush math, families, and textures. The live document remains authoritative raster artwork. Replay uses a bounded resident tile cache with lossless temporary disk backing; it no longer fails merely because the drawing spans more than 512 tiles. Preview rendering has its own serial worker and ignores superseded results. The preview has a fixed-size viewport; loading feedback overlays it and is hidden during playback so controls do not shift or flash between frames. Playback waits for each completed frame before advancing; seeking stays available during rendering. Failed actions reset replay so retry cannot silently skip them. Slow or failed preview steps are included in local diagnostics. Playback/scrubbing happens in a modal **Export → Drawing progress** view, outside the input path; backward seeking rebuilds from the start in this version. Export shares the existing GIF/MP4 encoder, renders one frame at a time, and uses 12 actions/second with a maximum 1280 px edge. The preview uses at most 960 px. Whole completed actions appear at once; this is not real-time pen-motion playback.

Animation activation and canvas resizing stop process recording, preserving a contiguous prefix and displaying the reason in Drawing progress. They do not prevent editing or saving artwork. Budget/error stops do not resume automatically. The legacy combined image/animation/resize stop can resume when opening a static, same-sized document: an explicit recovery checkpoint captures the current artwork, preserving the earlier prefix and marking the missing interval as a jump. A corrupt/unknown recording header is isolated from artwork loading and its original file is preserved on save. Unknown brush or native renderer versions fail replay rather than substituting current brushes.

Project saves request a recording snapshot barrier at the same moment as the artwork snapshot on the UI thread, then await encoding on the save worker. This preserves the same history prefix even when the user continues drawing while a save is queued. No input-thread compression or I/O is introduced.

Imported images are recorded once as source-resolution PNG assets on the encoding worker. Layer metadata retains image dimensions and center/scale/rotation; image erasing and undo use exact source-mask tile patches. Replay composites these with paint layers in document order, including visibility and opacity. Native image drag/pinch/twist defers process metadata capture and thumbnail updates until the last finger is released (or cancellation keeps its final transform). Intermediate positions are not replay steps. Transforming an image never records a canvas-sized bitmap or repeatedly re-encodes the source. Source decoding is included in the bounded recording queue estimate.

Layer and background opacity sliders update the live canvas throughout a drag, but process metadata is captured once when the slider is released. Intermediate opacity values are not replay steps.

### Animated fill

`AnimatedFill` reads selected-layer pixels and builds an isolated sparse tile
preview using four-connected propagation ordered by Euclidean distance from the
drop. Each queued pixel inherits at least the arrival radius of its predecessor,
so the circular front cannot appear beyond a closed boundary. A fixed 24/255 tolerance
compares alpha and premultiplied RGB against the seed. Selection boundaries are
hard limits. Edge cleanup visits eight neighbors and extends at most two softened
pixels without adding them to the propagation queue. Solid outline pixels stop
cleanup. Transparent seed regions underpaint translucent ink; recoloring estimates
the old region's contribution from a nearby stronger boundary reference that fits
the edge's premultiplied RGBA mixture. It replaces both color and alpha contribution,
including translucent fringes and diagonal corners. Commit replaces only the
preview's nontransparent footprint instead of compositing old color underneath it.
Solid outlines and unrelated neighboring colors stay unchanged.
Preparation runs on a dedicated worker. Source tiles are copied lazily, only when
reached, via short main-thread tile-copy requests; no full-layer snapshot is made.
A 32 MiB FIFO cache evicts and reloads source tiles instead of aborting a spill.
A revision check before commit rejects inconsistent reads and retries against the
edited layer. The result waits for any wet stroke to finish before inserting its
single tile-snapshot history transaction. Layer/frame replacement invalidates
pending results. Cancellation is checked between bounded worker batches.

Preparation also records each pixel's connectivity-aware arrival radius. These
are stored as sparse unsigned 16-bit values, then normalized into sparse ALPHA_8
masks. The finite document bounds result allocation; there is no 128-tile fill cutoff. `FillReveal` thresholds those masks
against an elapsed-time clock using `GestureSettings.fillAnimationMillis`
(250–5,000 ms, default 500), compositing immutable
before-history tiles with current raster tiles at the original layer opacity.
The mask and original pixels are independent of Pencil's preview. A tile modified
after fill commit reveals immediately; later strokes and erasures remain real
raster edits, with ordinary history order. No Ink strokes are involved in fill.

Stopping or detaching discards only the visual effect once committed; undo removes
artwork through ordinary history. Autosave/export and process recording use the
complete committed pixels, never a partially revealed frame. Source snapshots,
arrival data, and preview pixels are released after preparation/commit; reveal
masks are released at animation completion or cancellation.

Fill duration is a local app preference persisted by `GesturePreferences`, not part
of the project format. Color-drag callbacks optionally warm one `FillRequest`
after a stable hover. A request may pause on its worker or hold a completed result;
its main-thread continuation resumes or accepts it only after release. A nearby
release must match both the captured revision and the prepared connected region,
so crossing a thin closed line cannot apply the wrong cached fill. Cancellation
resumes any paused continuation only to release its resources. Native drop feedback
is transient view decoration, separate from artwork, history, and Pencil previews.

During released fill preparation, the existing worker accumulates a bounded coverage grid and publishes immutable low-resolution snapshots to the native view at most every 80 ms. The faint loading silhouette grows from real reached pixels, with a small outward bloom until the first snapshot. Request identity and document revision gate delivery; completion/cancellation clears the preview. It remains outside tiles and history and does not delay the full-resolution reveal.

## Multi-layer editing and move previews

Group selection expands to stable member layer IDs. A multi-layer erase captures its targets at pointer-down, transforms samples and the selection into each image’s source coordinates, and edits only newly touched tiles. Completed target transactions are transferred into one compound transaction in the primary layer’s bounded history; cancelled gestures restore all live targets. Image sources remain immutable.

During a selection move, `RasterCanvasView` draws each selected raster layer outside the original selection and draws the selected portion again with the live translation. Selected images use translated render transforms. The selection path and layer IDs are captured once; pointer samples update only native preview coordinates. No per-sample tile snapshots, thumbnail rendering, palette sampling, or Compose state are involved. Partial-opacity raster layers use a visible-region compositing pass to apply layer opacity once. On release, sparse tile movement commits once. Each destination tile looks up at most four translated source tiles instead of scanning the entire source selection.

### Transient selection composition and reference coverage

`SelectionRegion` composes polygon/ellipse boundaries using platform-free boolean
operations; Android converts them to native `Path` operations for clipping and
editing. Region containment evaluates the same composition for fill/input tests.
Image erasing transforms the complete region tree into image coordinates.

`StrokeStyle.referenceStrokes` carries a platform-free coverage contract.
Android `ReferenceStrokes` lazily captures alpha bytes only for reached 256 px
source tiles, shared by the targets of a multi-layer erase. No whole-layer copy is
made at stroke start. Rendering isolates the stroke, applies source alpha, then
composites onto the destination. Same-layer paint uses source-atop to preserve
existing alpha. Reference painting uses cancellable native sparse-tile updates
and the existing bounded undo transactions. Pixel Line retains its endpoint preview.
The source layer ID is session state; document schemas are unchanged. Process
recordings encode tile patches for reference/compound-selection strokes so replay
never silently drops their constraints when using the older stroke codec.

### Layer clipping

Runtime layers and saved/loaded layer records carry an optional `clipSourceId`.
Clipping is a compositing relationship: destination raster tiles and image assets
remain untouched. Native Canvas isolates the destination and renders source
coverage into a DST_IN group, including transparent gaps between sparse tiles.
Only the current clip bounds are isolated; there is no per-stroke full-layer copy.
Source coverage follows nested clipping and active animation cels while ignoring
source visibility and layer opacity. Cycles and dangling IDs are sanitized on load.
The canvas, layer previews, sampled composite colors, still/animation exports and
process replay apply this same relationship. Source deletion releases dependents.

### Transient shape recognition

`QuickShape` in `:core` fits geometric paths without platform types. Recognition
is deferred until a 650 ms stationary hold, capped at 512 input points, and
returns bounded sampled geometry. `DrawingSurface` owns the native hold timer,
pointer IDs, and temporary preview. On recognition it cancels the wet Ink mesh
or rolls back the affected live raster tiles, then previews the fitted samples
through the current brush's raster path. Pen-up commits one ordinary raster
stroke; no persistent shape objects or project-format changes are introduced.
Selection aspect constraints use the same platform-free geometry helper.

While a snapped shape is held, its original fitted geometry and contact samples
remain transient. Pointer movement adjusts from that original fit, coalesced at
16 ms intervals; pen-up flushes the final position immediately. Custom live
raster previews roll back only their touched tiles before replacing the shape,
and normal brush previews use the native raster view. All intermediate versions
remain outside undo history. Exact point closure is derived from stroke samples
and survives ordinary stroke replay without a project format change.

Photo transforms include independent X/Y stretch and an optional normalized 16×16 deformation mesh in `:core`. The immutable mesh is metadata; source assets and sparse source-coordinate masks remain authoritative. Local deformation rejects triangle inversions. Native input mutates transform metadata without per-sample Compose state or canvas bitmap copies. A shared Android photo renderer handles canvas display, thumbnails, export and process playback; inverse mesh mapping supports source-coordinate color sampling and erase placement. Photo gesture history stores bounded before/after transform metadata alongside the image mask's existing history.

## Native iOS target

`ios/` is a UIKit application targeting iPhone and iPad on iOS 16+. It links the
shared Kotlin core and Compose controls through `TipStrokeShared.framework`.
`AppleEditorBridge` exchanges settings/commands only; native pointer samples never
enter shared UI state. `NativeBrush` captures shared presets/pressure/tilt rules
at stroke start. Android's native drawing pipeline is unchanged.
`DocumentRecord` defines explicitly versioned Swift
metadata with UUID document/layer identities. `RasterDocument` owns immutable
256×256 RGBA tile images per paint layer and tile-local before/after stroke history.
Layer operations retain immutable image references without copying bitmap data;
history has a 32 MiB retention budget and a 128-operation cap. Image imports decode
and generate fitted tiles on the project queue, then publish one undoable layer
on the main thread. Layer blending is applied in both display and PNG composition.

`CanvasView` consumes `UITouch` and coalesced events directly. Each segment changes
only intersecting tiles; cancellation restores the before images. A native
`CALayer` per visible composite tile supplies display pixels at document resolution.
There is no full-document UIView backing bitmap, per-sample UI model publication,
or retained vector-stroke document. `CanvasViewport` uses native two-finger scroll
and pinch gestures. View resizing fits the canvas without changing document pixels.
The first port rasterizes directly during input; there is no separate predictive
wet-ink renderer. Native latency and brush quality require physical-device review.

The editor debounces saves after completed operations. Immutable CGImage references
capture consistent snapshots; encoding and filesystem work run on one serial
project queue. At most one save runs and one latest pending snapshot is retained.
Autosave defers during an active stroke. Backgrounding cancels provisional input,
captures the committed state and requests a finite iOS background execution task.
Returning to the gallery waits for the save and keeps the editor open on failure.
Initial document creation is persisted before editing is allowed. Failed loads
never open or save a replacement blank document.

The first iOS port has a separate format namespace and deliberately rejects other
formats. See `IOS.md` for implemented features and limitations; Android package
compatibility needs a lossless migration/import design before it can be enabled.

## Source directories

Shared core/UI code and portable tests live under `src/commonMain/kotlin` and `src/commonTest/kotlin`. Android entry points still use `src/main/kotlin` and `src/test/kotlin`. The `legacy/core/bin/` and `desktop/bin/` directories are IDE-generated copies, ignored by Git and not Gradle source roots.

## Media canvases (Android)

Gallery **Image / GIF / video** creates a document at the imported asset's oriented
pixel dimensions, with an empty paint layer selected and the timeline opened for
moving media. A timed overlay can reference the ID of the paint layer beneath it.
The canvas and eyedropper composite the backing track, paint and overlays in that order at each occupied depth.
The preview shares a two-megapixel sampling budget across depths. Still and motion exports
composite one depth at a time at the chosen output size. Still photos are normalized
once for EXIF orientation and retained as an image layer below that paint layer.
The existing editor image import continues to place images in an existing canvas.

A GIF or video becomes one immutable local `assets/media/timeline.source` beneath
native painting views. Import creates one empty drawing interval, not a frame slot
for every video sample. Each authored drawing has a stable ID, source start time,
and explicit duration in microseconds. Free scrubbing creates no cels. **Add drawing
here** snaps to the current drawing FPS grid. Holds apply only to paint; changing
FPS affects new drawings and subsequent hold adjustments, preserving existing
intervals and source speed. Later starts replace earlier drawings; expired drawings
leave gaps rather than revealing a superseded drawing. Painting requires an active,
loaded drawing and a completed seek. Navigation remains available in gaps.

Video preview uses `MediaPlayer` on a dedicated HandlerThread, outputting to a
`TextureView` beneath RasterCanvasView/Jetpack Ink. All three share the document
transform and clipping. The player clock drives drawing boundaries; no video frames
are read back into bitmaps for playback or timeline previews. Position UI updates
are throttled to 10 Hz; only drawing-boundary changes invalidate raster paint. A
session owns its player/surface/thread, and generation checks reject old callbacks
after seeks, pause, or teardown. Seek requests coalesce to the latest pending time.
The timeline shows authored drawing chips, with no video thumbnail decoder/cache.
An eyedropper gesture captures one bounded video bitmap, reused until the gesture
ends; there is no per-sample readback.

GIF preview uses one persistent `Movie` decoder on the animation worker, one
in-flight request and one replacement request, and a 1280 px preview edge. Playback
uses elapsed source time at 1×, skipping late previews instead of slowing the clip.
Only active, next, and requested onion-skin cels are prefetched. Inactive edited
cels spill to immutable private PNG files via a separate worker and revision-checked
COW leases; clean cels unload. Cold histories are released after backing succeeds. Media playback runs once; Play at the
end restarts it. Ordinary cel animation retains its playback modes and editing UI.

Editor and gallery exports retain cold cels as disk handles. Export runs on the
project worker using a persistent `MediaMetadataRetriever`
(or `Movie`) and one composed output bitmap at a time. **Smooth video + held
drawings** uses the source cadence (container rate/average, 30 FPS fallback);
**Video at drawing FPS** samples at drawing FPS. Both cover the original source
duration, choosing the paint interval independently at every timestamp. Fractional
rates retain microsecond timestamps, and MP4 has an explicit final end timestamp.
PNG sequences include FPS and duration in timing.json. GIF is capped to 50 FPS
with cumulative centisecond timing; its final duration can round to GIF precision.
Video preview respects native variable-rate cadence, while export samples to a
constant cadence, not the original variable-rate timestamp sequence.

Video bitmap extraction (import validation, edited-track previews and export)
tries scaled `OPTION_CLOSEST` frames first. If Android returns null or a codec
runtime exception, it requests an unscaled frame at the same timestamp and
downscales it on the worker, preserving the decoded orientation/aspect ratio.
The full-size temporary is recycled immediately; source dimension limits still
apply. A successful unscaled fallback is remembered for that decoder. If both
paths fail, the retriever is released and reopened once before reporting an
actionable error. It never substitutes a distant keyframe or a stale preview for
an export frame. Recovery/failure details are recorded in bounded local
diagnostics. Hardware `MediaPlayer` playback is unchanged.

Video audio is not imported or exported. Media timelines do not support live
stroke/image-motion recording. The source remains at its current displayed size and canvas
origin when paper edges resize; it is not a movable layer. Import is transactional
on the project worker: 8192 px/side, 16 megapixels, 512 MiB/asset (32 MiB GIF),
24 hours maximum, and 10,000 authored drawings. Export is limited to 36,000 output
frames and 4096 px/side for MP4, subject to device encoder support. Sources are
never silently trimmed or resized. Atomic saves hard-link immutable source bytes
where supported, otherwise copy them. Portable projects include the source.
Resolution reduction is a separate transaction from paper-edge crop/expand.
`ResolutionReduction` captures COW leases on the surface thread, prepares tiled
resamples and disk backing on the project worker, then replaces stores atomically
on the surface thread. Layer/frame IDs, ordering, clipping/grouping and timings
survive. Image transforms and `MediaSource.canvasScale` carry the uniform scale;
source assets and source-coordinate erase masks remain intact. Native video,
GIF preview, color picking and export apply the same media scale. See PERFORMANCE
for working-set bounds and PROJECT_FORMAT for schema 8.

### Single-track media editing

`:core` owns `VideoEdit`, immutable clip ranges, keyframe interpolation and overlap
math, with no platform types. Android `MediaSource` adds a composition of local
encoded assets. `ClipFrameDecoder` uses at most two active native video/GIF
decoders, bounded photo previews, and a native Canvas compositor. Preview,
thumbnails, still export, and animation export share this compositor. The
original unedited single-video path still uses MediaPlayer.

Edited playback uses a wall clock and latest-request coalescing on the decoding
worker. Completed playback previews are presented even if a newer request is
queued; scrubbing presents only the latest requested frame. Drawing overlays
advance to the decoded frame's timestamp to keep media and paint aligned.
Timeline controls publish metadata only; pen samples remain in DrawingSurface.
Imports and saves run on the project worker. Immutable working assets use private
files with weak leases held by the runtime/history/snapshots, and old-process
working files are removed on first import. Atomic saves hard-link source files
where supported, with copy fallback. Resolution reduction clears timeline undo
alongside raster undo to avoid restoring incompatible canvas scales.

## Android raster acceleration

Android 14+ custom stamps retain bounded RenderNode batches for the wet stroke,
then use a bounded 1024/2048 px GPU tile atlas to commit full-resolution sparse
pixels. Old preview batches use a bounded display-resolution compositing layer;
the original nodes remain available for full-resolution completion. Actual
Ink mesh bounds determine reached tiles. These are rendering details; the layer
model and project format remain raster-based and unchanged.

Pencil and ordinary eraser input accumulates all samples and flushes them together
once per display frame, with a synchronous final flush before pen-up commit.
Cancellation removes the queued frame and restores the existing transaction.
The eraser's per-pixel nearest-centerline kernel is implemented in a small Android
NDK library (`drawing-android/src/main/cpp/eraser.cpp`). It only operates on the
current tile's gesture-owned arrays, never owns document bitmaps, and does no I/O
or callbacks. Native loading is warmed during surface initialization. The Kotlin
implementation remains the host-test/unsupported-load fallback; device tests
compare both implementations byte-for-byte over pressure changes and crossings.
`:core` and the native iOS surface are unchanged.

Soft Airbrush commits blur neighboring tiles together in bounded 1024 px
coverage regions before copying into the permanent 256 px tiles. Selection clips
are applied during coverage rendering; reference-constrained paths keep the prior
painter. Exact raster patches preserve these pixels in process replay. The frozen
v1 renderer is unchanged.

Undo transactions retain only opposite-state tiles, losslessly compressing large
compressible snapshots. Undo/redo swaps this state with current layer pixels; both
stacks contribute their current retained size to the bounded history budget.

User-initiated exports are owned by `ExportService`, not a Compose dialog. The
service holds one export at a time on the serialized project worker, with a
foreground notification and app-wide status observer. Animation encoding reports
frame progress; preparation and editable-package copying use indeterminate
progress. Editor exports capture their raster snapshot before queuing work.
Completion/failure is shown in-app and in a notification (subject to Android's
notification permission). Leaving the activity does not cancel an export.
Exports are not automatically resumed after process death or force-stop.

Hardware video sessions only pause a player that is actually playing; Prepared
is not a legal MediaPlayer pause state. Prepare/seek operations have a 30-second
timeout and one fresh-player recovery attempt. Stale callbacks are ignored after
player replacement, and local diagnostics record failures/recovery attempts.
Opening a project reports manifest/layer/cel/history stages; the canvas reports
elapsed loading time while waiting for the video frame and cel. Local codecs do
not provide a reliable percentage, so these stages use an indeterminate spinner.

MP4 export selects AVC encoders that advertise support for the requested output
format, trying the next compatible encoder if configuration fails. This supports
small exports that the default hardware encoder rejects, while retaining hardware
encoding for supported sizes. Unsupported size/rate combinations report actionable
export errors rather than a blank vendor CodecException.

### Shared image and selection deformation

Core `PhotoWarp` supplies local deformation, perspective corners, and coarse
control grids backed by the fixed 16×16 triangle mesh. Android routes handles
through native MotionEvent input. Image edits retain original assets and masks;
selection sessions capture only selected sparse raster tiles once, preview from
those originals, and commit affected tiles as a grouped undo transaction.
Selection mesh triangles are clipped to source tile boundaries before drawing,
so tile edges use the same mapping in preview and commit. Conservative per-tile
mesh footprints cull invisible sources and bound destination allocation; no
full-canvas bitmap or per-pointer-sample tile copies are used. Closing a session
releases its preview snapshots. Mesh foldovers are rejected to preserve inverse
mapping for image masks. iOS transform parity remains roadmap work.

### Native Apple editing adapters

UIKit owns selection outlines, tools and coalesced pointer input. Commands mutate
only affected 256 px tiles through one bounded transaction. Fill prepares sparse
output on the project queue, then publishes on the main thread. Selection transforms
capture bounded cutout tiles; stamp batches copy each touched tile once per batch.
Smudge exchanges source/destination premultiplied color and alpha in bounded patches.
No per-sample Compose state or full-layer stroke snapshot is introduced.

Core owns shape/grain coverage, stamp placement, quick-shape recognition and timeline
playback rules. Compose owns the shared saved-palette controls. Platform services
retain file picking, image decoding, UIKit presentation, raster rendering and exports.
Apple schema 3 stores frame tiles separately and undo entries identify their frame.
Inactive Apple frames currently stay resident within the global tile limit; Android's
disk-backed cels, media engine and non-destructive image/mesh adapters remain separate
migration work. See `IOS.md` for exact implemented and missing workflows.

### Clip audio in the shared editor

The optional timeline field `sounds` stores a list of independent timed clips
with a project-local asset, source edit and absolute start in microseconds.
`mix` stores speed, direction, volume, mute and fade lengths. Missing settings
play forward at the original rate and volume. Source offsets count from the
playback edge at the chosen rate. The drawing clock remains independent.
Extracting sound reuses the source file and mutes the video in one undo step.
Editable archives carry the source files in `assets/sounds` and reference
them from the animation manifest.

`media_lane.dart` handles selection, zoom, trim and movement. A gesture commits
one snapshot. Sequence gaps are rebuilt from absolute positions. Only explicitly
selected clips move. `soundtrack.dart` uses one mix graph for preview and MP4.
For whole loops up to ten seconds the preview trims or pads one cycle to the
drawing or video duration at 44.1 kHz. Short cycles repeat inside a PCM file
of at least four seconds. The player loops that file to avoid seeking on
every frame wrap. Ping-pong skips both endpoints on the return leg. Longer
cycles, range playback, a single pass and extended audio auditions use AAC.
Scrubs play brief samples. The audio strip can audition a longer take
past the last drawing without creating frames. The export cuts audio at the
animation boundary. Progress recordings, GIF and PNG exports stay silent.
