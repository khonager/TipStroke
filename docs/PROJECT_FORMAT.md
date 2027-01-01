# Native project format

## Sprite sheets

This is a flattened interchange for drawn animations. Keep the editable .tipstroke project for the original layers, audio, guides and editability. Import creates an independent raster animation. Movie tracks use the existing clip exporter.

A sheet has one unscaled transparent RGBA cell per authored drawing in row-major order. It includes visible layers, shared backgrounds and the final page rotation, excluding the paper. The first cell starts at the top left. Padding is the gap between cells. A larger cell centers the complete frame, with an odd extra pixel on the right or bottom. Empty slots at the end of the last row are transparent. No packing by visible bounds, automatic trimming or color quantization is applied.

The optional ZIP contains exactly two entries, sheet.png and timing.json. Metadata format TipStrokeSpriteSheet, version 1, includes the optional name, order row-major, columns, rows, frameCount, padding, cellWidth, cellHeight, frameWidth, frameHeight, fps, playbackMode, exposures, and optional repeats. Exposures are integer ticks from 1 to 600 in forward frame order. FPS is 1 to 60. Repeats are inclusive zero-based first and last indices, with passes from 2 to 99. ONCE, LOOP and PING_PONG use the same timeline semantics as the editor. A bare PNG has no declared holds, clip name, crop or repeat ranges. Import uses the full designated cell and one tick per frame at the chosen rate.

A single import or export is limited to 4,194,304 sheet pixels, 8,192 pixels per side and 512 potential 128 × 128 paint tiles across all frames. The input limit is 24 MiB. These safeguards bound decoding and editable paint allocations. Larger timelines can still use PNG sequence export. See [the codec](../lib/sprite_sheet.dart) and [its checks](../test/sprite_sheet_test.dart).

## Adaptive Hybrid

Choose **New drawing → Canvas type → Hybrid** in Development. This opt-in experiment uses a separate `hybrid-v1/ah-…` folder with `format` set to `adaptive-1`. Its `tip-world-adaptive-1` store uses format 2 checkpoints. Older builds skip these gallery entries. Existing Pixel and Hybrid projects retain their previous formats.

Each wash records the world samples, pen axes, timing, color, brush recipe, seed and its world-aligned working grid. A sample spans a power-of-two distance chosen from the screen density and complete brush footprint. Adjusting the sample spacing keeps the grid within 64 tiles of 128 × 128 samples. The brush can extend beyond the screen. When a path outgrows its grid the complete contact is replayed on a fitting grid. There is no later native-area paint pass. A busy pen may briefly show the thin input trace while earlier contacts finish.

The writer stages immutable pigment tiles and the command before replacing the alternate checkpoint. At the same grid, the latest version of a cell replaces its predecessor in the visible index. On a different grid, pickup samples the previous paint at the new sample centers. A preimage and result allow an approximate change in premultiplied color to be applied when zooming back into fine paint. Color mixing across grids can differ from a single high-resolution simulation. The decoded caches are bounded. History stubs, spatial references and persistent disk use grow with drawing complexity.

A screen-filling wash at coarse pitch can send just the camera crop plus a one-sample border to the display. The worker retains the complete bounded grid, including offscreen pickup. Over finer paint the preview estimates added coverage from pigment changes, so small color or alpha differences can remain when the exact mixed surface appears. One same-grid successor can borrow the terminal pigment while a checkpoint is being written. The writer verifies its parent publication and revision before reusing any work. A failed publication cannot advance the chain.

When the finest visible grid has more than one world unit per sample and the samples occupy at least two output pixels, the display and PNG interpolate premultiplied color with neighboring samples on all sides. Export chooses one grid for the crop across all strips. Mixed views with a native or finer grid retain their fine point sampling and can still show stepped coarse deposits. Display reconstruction changes no pigment hashes or brush commands. It cannot recover grain between samples.

The export crop is the visible world rectangle. 1× corresponds to its physical display pixels and 2× or 4× multiplies the output dimensions. Pen and rectangle geometry is redrawn at output resolution. Watercolor keeps its working detail, so large exports and zoomed washes may show larger samples. Choose ordinary Hybrid when a new high-resolution simulation of the paint is needed.

## Experimental Hybrid canvas

Existing fixed-density Hybrid drawings still open with their original engine. New Hybrid drawings always use Adaptive. Each canvas has its own local directory under `hybrid-v1/h-<32 hexadecimal digits>`. The index checks the directory ID and metadata version before opening, renaming or deleting. The gallery never passes these directories to the regular drawing reader. Stable does not list them. Switching channels is an in-place app update only when the signer matches and the build number advances. Uninstalling can erase local projects.

Each completed contact publishes immutable objects and a checksummed pointer to the active history. The reader checks the newest of two alternating heads and can recover a prior complete checkpoint. A single writer owns a canvas. Restart may lose an uncommitted contact. Undo/redo moves the history cursor. Object and history storage can grow over time. The gallery cover and camera are derived or optional. Neither is an artwork backup.

Round pen and rectangle geometry stays above a separate pigment plane. Watercolor Wash picks up existing pigment there, at one sample per world unit. The disk reader caches up to 32 native tiles. Geometry has a separate 24-tile display cache. A large wet footprint still takes time and disk space. Two-finger pan and zoom, mouse wheel zoom and secondary-button pan change the camera.

During a Watercolor Wash contact, the editor feeds the same brush, pressure samples and seed to a temporary viewport worker. It uses the last committed pigment under the outlines. A thin orange trace covers startup and waits for earlier paint. The temporary view samples up to 64 tiles of 128 × 128 pixels. A zoomed-out view or a large footprint beyond the sampled margin can change the mix as the full contact settles. Only the completed native contact enters history, storage, thumbnails and export.

**Export visible canvas** stages and validates a transparent PNG at 1×, 2× or 4× world resolution. The default preserves the stored pigment. **Recompute watercolor** replays paint at export density and may change the mix. The PNG is a flattened region, not an editable project. This experiment offers no Hybrid interchange, SVG import, ordinary layer stack or full brush library. Keep important originals and exports separately.

The export dialog samples finalized output tiles in scan order into a preview up to 192 pixels per side, with a single image update in flight. Watercolor reconstruction precedes the first tile. In the same open drawing, the previous PNG time for an unchanged region and revision gives a rough range based on pixel and tile counts. Recomputed paint requires a measurement at the selected scale. The live estimate covers the remaining tiles only. Destination time is unknown. No timing, preview or export state is added to the document.

## SVG layers in a drawing

Choose **Layers → Layer types → Import SVG** in a regular drawing to fit the file to the page without stretching. **Add SVG layer** starts empty. **New → Vector · SVG** opens the same editor with an empty path layer above a paint layer. Layer options include **Transform SVG**, **Edit paths** and **Export SVG**.

Above one physical pixel per drawing pixel the editor can display the original SVG paths at screen detail between the visible paint layers. While uploads, temporary effects, media previews or ink are in progress, or if the visible paint planes exceed the texture budget, it uses the standard composite. The display cache is disposable. PNG output still uses the chosen export dimensions, and moving the camera leaves the stored drawing and SVG geometry unchanged.

On a path layer the pen draws editable round strokes with the current size and opacity. **Select → Points** exposes points and straight, rectangular and elliptical shapes. Drag a point or move a path. A marquee selects whole touched objects for copy, removal, uniform scale, flip, rotation and move. Bucket fill recolors objects and closed outlines. Lasso fill adds a polygon. The eraser removes touched objects. Each completed gesture shares the drawing's undo stack. Canceling a pointer discards the current draft.

Texture brushes, wet paint, smudging and other pixel effects require paint. **Make paint copy** hides the original, preserves its paths and creates an independently editable paint copy at document resolution. Undo restores the original. Dependent layer stacks can require unlinking first. Text remains a separate lettering layer. The input limits below still apply. This is a finite drawing.

[Layer capabilities](../lib/layer_content.dart) separate source editing from paint access. Stack order, clipping, visibility, opacity, picking, thumbnails and blending use the ordinary layer compositor. A path layer in a timeline spans all frames. Existing SVG-only projects retain their independent vector frames and original editor.

The [source](../lib/vector_source.dart) stores the supported geometry in document coordinates as canonical SVG paths, including cubic controls and fills. Paths preserve separate fill and stroke alpha. Empty layers retain an empty canonical SVG. Simple paths, lines, polygons, rectangles, circles and ellipses with solid colors are supported. Convert text to outlines and flatten group transforms before import. Scripts, external images, styles, gradients, filters and unsupported attributes are rejected. The input limit is 4 MB, 2,000 marks and 100,000 points. Export SVG writes the selected geometry. Export PNG renders the composited page including layer appearance. Use editable exchange to keep both sources and layer settings.

Only mixed documents use local `tipstroke.tiles` version 2. Each `vectorFile` points to an immutable sibling `.svg` blob under the same generation retention rules as paint. A paint-only edit reuses that blob. The document-resolution sparse tile cache supplies previews and progress stills. Missing or malformed geometry cannot be opened as editable paint. Geometry changes regenerate affected layer tiles from the source. The projection grid stays anchored to the page so partial and full path projections use the same antialiasing boundaries. Pre-existing drawings and progress stills retain version 1.

In a `.tipstroke` archive, a raster-compatible layer with `vectorAttachment: true` has one source at `layers/<id>/artwork.svg`. A current importer reprojects the source regardless of the compatibility PNGs. Older readers may display only those PNGs and lose editability on re-export. Use current versions on both devices.

## Editable text angle

A layer’s optional `lettering.rotation` is a clockwise angle in radians around the text centre. Missing or invalid angles default to zero. Both the local drawing and editable exchange keep this value and the rotated raster tiles. Resizing the canvas translates the centre without changing the angle.

## Paint coverage

When buildup is off, a mixed pixel may need its undercolour and the last applied pigment with alpha. Clear single-colour layers already store coverage in their pixels. Older files open without additional data. Their previous colour mixtures cannot be separated retrospectively.

The local layer manifest can contain `paintCoverage` keyed by frame ID and then by raster tile index. The empty frame ID identifies the current or shared raster. Each referenced `.coat` file belongs to the same immutable generation as its paint tile. Autosave reuses unchanged files, recovery validates them and previews skip them. The in-memory document codec stores the current raster's tile entries as base64.

[The codec](../lib/paint_coverage.dart) compresses up to 64 ordered blocks per 128 × 128 tile with zlib. Each 16 × 16 block starts with a one-byte block index followed by eight 256-byte planes, first the underlying ARGB word and then the applied ARGB word, least significant byte first. Zero ink means no entry. Decoding bounds both input and expanded size and rejects duplicate or out-of-range indices.

Editable `.tipstroke` exchange stores the same compressed bytes as base64 in optional PNG text entries named `TipStroke.coverage.1.X.Y`. X and Y are quadrant offsets of 0 or 128 inside a 256 × 256 native tile. Readers can display the ordinary RGBA independently. Import reads straight channel values to keep translucent edges exact. A flattened image export omits the coverage information.

## Opening shared projects

Animation metadata can contain a `repeats` array. Each entry references the inclusive first and last frame IDs (`first`, `last`) and a total `passes` count from 2 through 99. Without this field, each source frame plays once per traversal. Sections do not overlap. Audio keeps its absolute timing.

Opening a `.tipstroke` attachment imports an independent editable copy through the gallery’s existing package reader. Android accepts View and Share content URIs. Chat apps can report a generic binary or ZIP type and hide the filename in the URI, so Android may also offer TipStroke for unrelated files. The host checks the display name when available and Flutter validates the package. iOS registers the `dev.tipstroke.project` document type and handles file URLs on scene launch and resume.

The host stages a temporary file off the UI thread when the gallery is ready. If another drawing is open, return to Drawings to finish importing. A single imported project opens immediately. If a chat app omits the system chooser, save the attachment and use **Drawings → Import → TipStroke project**.

## Gallery upgrades and package layout

[Flutter upgrades](NATIVE_RETIREMENT.md) preserve previous Flutter drawings and settings. The gallery never scans another editor's files. Earlier native formats below describe the historical package schema. Current Flutter exchange retains supported data and recording sidecars. Native-only Android recording commands require the archived renderer.

The editable package has a versioned directory layout.

```text
manifest.json
thumbnail.png
layers/<stable-layer-id>/tiles/<x>_<y>.png
layers/<image-layer-id>/mask/<x>_<y>.png
assets/<content-hash>.<source-extension>  # original imported image bytes
brushes/<brush-id>.json       # only referenced custom assets
vectors/...                   # only when real vector layers exist
animation/cels/<stable-layer-id>/<stable-frame-id>/<x>_<y>.png
```

The app-private `drawings/` root also contains `gallery.json`, a separate versioned index of top-level drawing IDs and named stacks. It owns only presentation order and membership. Drawing directories keep their stable IDs and locations when reordered or stacked, so gallery organization cannot corrupt artwork and can be rebuilt by reconciling the index with existing manifests. Empty or one-item stacks dissolve automatically.

`manifest.json` begins with `schemaVersion`, stable document/layer IDs, canvas dimensions, ordered typed layer records, transforms, opacity, visibility, and modification time. It also stores a gallery-preview orientation as zero through three quarter-turns; this is snapped from the editor camera on save and never rotates the underlying artwork. Raster layer records also carry optional color-usage weights for the editor's most-used-color shortcuts; the raster tiles remain the artwork source of truth. Image layers may carry sparse mask tiles in original image coordinates; absence means the source is fully visible. The transient editor selection is not persisted. Version 2 adds image masks and still reads version 1 projects. Projects without usage metadata infer an approximate palette from sparse raster tiles on the project I/O thread while loading. Unsupported schema versions produce a clear load error. Color-space metadata remains migration work. Portable archives retain the project files and their unknown fields verbatim, except for the document ID assigned on import.

Layer records may also carry an optional `groupId`. Layers with the same ID form a contiguous organizational group in painter order. A group defaults to visible at full opacity. When adjusted, each member stores an optional `groupAppearance` object containing group `visible` and `opacity`, plus `memberVisible` and `memberOpacity` for the layer’s own controls. The ordinary layer fields store the combined visibility and multiplied opacity for existing version-3 readers and raster export. Live slider previews never enter saved metadata. Ungrouped layers omit it. Moving a layer out of a group clears its ID; groups with one member dissolve.

Version 3 adds an optional `animation` object to the manifest and still reads versions 1 and 2. It stores ordered stable frame IDs, per-frame exposure counts, selected frame, FPS, playback mode, onion settings, shared background layer IDs, and image transforms keyed by layer and frame ID. An animated raster layer's sparse cel tiles live under `animation/cels/`; its ordinary `layers/.../tiles/` directory remains empty. Shared raster layers keep their ordinary tile path and are never copied into every frame. Image source bytes and erase masks remain shared by the image layer, while frame transforms are metadata. Deleting a frame removes its cel references when the next atomic save replaces the project directory.

The manifest also stores `backgroundColor` as an ARGB integer and `backgroundOpacity` from 0 to 1. These document-level values render beneath all layers and default to opaque white when absent in older projects. Transparent export omits this background; regular PNG and WebP export retains its opacity, while JPEG composites it over white.

Autosave writes to a temporary sibling directory on the project executor and atomically replaces the prior committed revision, retaining a backup until replacement succeeds. It snapshots immutable allocated tiles and never encodes or writes from the input path. Autosave runs periodically, on app backgrounding, and when returning to the gallery.

If Android terminates the process between moving the prior project to `.<id>.backup` and installing its replacement, the next gallery listing or project open restores that committed backup when the target is absent. Recovery and the directory swap share a lock so recovery cannot race a live swap. Invalid saved PNG tiles fail loading instead of silently becoming missing paint. Neither an unreadable project nor a restored missing document is replaced with a blank drawing.

Image layer records refer to an original asset by stable ID and store transforms and masks separately. Saving copies the original encoded bytes into `assets/`; it never saves a canvas-sized resample as the layer source. Mask tiles contain only alpha-removal coverage and remain sparse at source resolution.

No empty future directories are created. PNG/JPEG/WebP export uses the same back-to-front layer snapshot and finite canvas bounds as thumbnails. The gallery directories are app-private; portable `.tipstroke` packages provide transfer and import.

## Optional process recording

`process.tsr` is an optional sidecar inside the atomic project directory. Existing schema-3 artwork stays compatible; recording has its own `TipStroke-process-2` header (the reader also accepts version 1), canvas dimensions, optional stopped reason, action count, and length-prefixed independently gzip-compressed actions. Actions contain layer/background metadata, explicit v1 brush/style/sample commands, or tile-coordinate/PNG replacement patches (zero length deletes a tile). Action 3 embeds a source-resolution PNG for an imported image; image metadata includes dimensions and transform, while `<layer-id>:mask` patches retain non-destructive erasing. Action 4 marks a recovery discontinuity and clears replay state before a current-artwork baseline. Older apps reject these unknown actions during replay; authoritative project artwork remains compatible. Native Ink commands retain the finalized input batch and `androidx-ink-1.1.0-alpha08` identifier. No video frames or temporary export videos are stored in the project. The recording snapshot is captured at the same logical point as the raster snapshot; subsequent edits cannot leak into a queued earlier save. Disposable replay-cache tiles live outside the project and do not change this format.

Saving snapshots the immutable compressed action list on the same serial executor after earlier captures, alongside the artwork snapshot. Gallery duplication copies the sidecar; deleting the project removes it. The compressed payload budget is 32 MiB with at most 30,000 actions; header/length overhead is additional. Corrupt/unknown sidecars are preserved when saving otherwise valid artwork, so they cannot silently erase history. Exported videos/GIFs are separate user-selected destination files.

## Portable TipStroke packages (version 1)

A `.tipstroke` file is a ZIP archive with `tipstroke.json` (`format: "TipStroke"`, `version: 1`, and a `drawings` array of document IDs), `gallery.json`, and complete project directories at `drawings/<id>/`. One format supports a single drawing, selected drawings, or the whole gallery. It preserves sparse layers, source image bytes, masks, animation cels/timing, background settings, thumbnails, and optional process recordings. Gallery metadata includes only selected drawings and preserves their stack names and order. Undo history and editor camera state are not portable project data.

Gallery **Import** opens Android's document picker. Imports are staged privately, checked for supported versions, safe paths, duplicate IDs, required assets and valid tile dimensions, then installed as new document IDs. Layer and frame IDs are retained. Existing drawings are never replaced; repeated imports make separate copies. Failed imports remove staged/new directories. Packages have limits of 2 GiB expanded bytes, 100,000 entries, and 10,000 drawings. Future unsupported package/project versions are rejected. Import does not interpret media ZIP exports as editable projects.

Gallery **Export / select drawings** supports individual or multiple selections and **Select whole gallery**. Each drawing's menu also provides Export. TipStroke export preserves editability; PNG/JPEG/WebP flatten the selected frame, and MP4/GIF/PNG-sequence require animation in every selected drawing. Multiple media exports are bundled in an ordinary ZIP with numbered filenames. Media render sequentially, holding one drawing at a time; package copying and rendering use the serial project I/O executor. The editor also offers editable TipStroke export after committing its current state.

Version 4 adds optional `clipSourceId` to raster and image layer records. It names
another stable layer ID and changes compositing without modifying either layer's
pixels. Absence means unclipped. Versions 1–3 still load as before; invalid links
are removed when constructing runtime layers. Version 4 prevents older readers
from silently displaying clipped artwork incorrectly. Portable import/export and
process-recording layer metadata preserve clipping IDs.

Version 5 adds optional `stretchX`, `stretchY` (positive finite floats, default 1) and `warp` to image transforms, including animation cels. `warp` is a row-major flat array of 578 finite normalized coordinates: X/Y pairs for the 17×17 vertices of a 16×16 mesh. Absent mesh means identity. Original assets and source-coordinate sparse masks are unchanged. Readers accept versions 1–5; older readers reject version 5 instead of silently displaying an undeformed image. Process metadata includes the same optional fields; recordings stop with an explicit status if metadata would exceed the legacy UTF record size.

## iOS local projects (separate format)

iOS writes `format: "dev.tipstroke.ios.raster"` and selects schema 4–7 according
to the document contents. The reader accepts versions 1–7. Version 2 adds stable blend-mode names (matching `LayerBlendMode`),
`locked` and `alphaLocked`; absent fields in version 1 default to NORMAL/false/false.
Existing documents are upgraded on their next successful save. Unknown schema
versions and blend modes fail validation rather than being silently flattened.
The editable Android archive is generated on export. The local revision lives
under Application Support/TipStroke in the app sandbox.

```text
<document UUID>/current                       # atomic revision UUID pointer
<document UUID>/<revision UUID>/manifest.json
<document UUID>/<revision UUID>/<layer UUID>/<x>_<y>.png
<document UUID>/<revision UUID>/frames/<frame UUID>/<layer UUID>/<x>_<y>.png
<document UUID>/<revision UUID>/thumbnail.png
```

The manifest stores identity, name, finite dimensions, modified date, selected
layer ID and back-to-front layer metadata (ID, name, visibility, opacity, blend
mode, lock flags and tile coordinates). Tiles are 256×256 sRGB PNGs; unallocated pixels are transparent over
configurable paper. Dimensions are 16–8192 px per side, with at most 32 layers and
512 resident tiles. Other cels can use private disk-backed tile files. Undo history is transient.

Apple schema 3 adds clipping-source IDs, a reference-strokes flag, optional paper
color/opacity and an optional animation record. Animation stores stable frame IDs,
selected index, FPS, playback mode, onion-skin preference and per-frame exposure
and layer tile keys. The selected frame uses the ordinary layer directories;
other frames use `frames/`. The selected frame's manifest tile lists must match
its ordinary layer lists. Loading validates every frame and all tile budgets,
rejecting missing pixels instead of opening a partial animation. Animated documents
support up to 10,000 frames. Reference-stroke coverage constrains subsequent
painting without changing export visibility. At most one reference is allowed;
clipping sources must precede their dependent layers.

Save writes a fresh revision completely, then atomically replaces `current`.
A failed save leaves the prior pointer intact. Old revisions are removed only
after publication; unpublished initial revisions are excluded from the gallery.
Open validates versions, dimensions, IDs, opacity, coordinate ranges, counts and
PNG dimensions, and fails explicitly on missing/corrupt tiles. An unreadable
project is preserved rather than overwritten with blank artwork. Process death
can still lose edits whose save has not completed. Both hosts exchange editable `.tipstroke` archives. PNG, GIF and MP4 exports
contain the rendered artwork.

Process version 2 adds action 5 to clear an individual raster store before a replacement baseline. Layer metadata may name a separate raster `store`, and `stores` retains inactive animation drawings in the bounded replay cache. Layer IDs and clipping relationships remain unchanged. Animated projects establish a fresh exact baseline when reopened so runtime store aliases need not be persisted.

Animation lazy loading is a runtime optimization: the on-disk PNG tile layout and schema do not change. Unloaded cel PNGs are retained in immutable private working files independently of the project directory so atomic autosave cannot invalidate their backing. Save links or copies those files without decoding; frame export decodes transient tiles on the export worker.

## Portable custom brushes

The independent `.tipbrush` package uses version 2 with brush schema 3 or 4 for
shape-and-grain definitions. Jetpack Ink definitions use package version 3 and
brush schema 4, with an `ink` object containing texture, aspect, roundness,
rotation, particle mode, accumulation, flow, and tilt size. They cannot also
contain `stamp`, and require the INK engine. Older readers reject the new schema. An optional
stamp definition embeds two bounded grayscale source images (shape and grain) as
base64 bytes and all current stamp dynamics. Version 1 / schema 2 and version 2 / schema 3 packages remain
readable. Imports allocate new local IDs. Library storage and package bounds are
documented in [Brush library](BRUSH_LIBRARY.md). Raster documents do not store live
brush objects; completed custom marks are permanent raster tiles, and process
recording uses existing exact tile-patch actions for them.

## Android version 7: independent media and drawing clocks

Readers accept versions 1–7. Optional `animation.media` contains `kind` (`gif` or
`video`), oriented `width`/`height`, `durationUs`, and source `frameRate` (a double).
Its encoded asset is `assets/media/timeline.source`; no URI grant is needed after
import. Optional `animation.mediaPositionUs` retains the scrub cursor, including
gaps with no drawing. `selectedIndex` retains an authored drawing selection.

Media drawing records contain stable `id`, `sourceTimeUs`, and positive `durationUs`.
Duration is absolute source time, independent of animation.fps; FPS is the drawing
grid. Intervals are start-inclusive/end-exclusive. Later starts replace earlier
ones, including overlap; an expired later drawing never reveals older paint.
Ordinary cel projects keep exposure-based timing and omit these fields.

Version 6 media projects migrate by retaining painted/image cels and their stable
IDs/timestamps, removing empty source slots, and converting exposure/FPS to explicit
durations. A completely blank project retains one initial drawing. Source cadence
is read from the file when older manifests omit it. Early builds using
`assets/timeline.source` are normalized to the canonical path on the project worker
without deleting the original before a successful save. Earlier rearranged/held source
slots now follow original video time; media speed is always 1×. Migration happens
in memory and is written by the next normal atomic save. Older apps reject version
7 rather than dropping timing information. Blank cel directories stay absent.
Portable packages preserve the source and timing fields.

Export timing is a per-export choice and does not modify the project. MP4 remains
silent; PNG timing.json includes output FPS and source duration. Still exports and
gallery thumbnails composite the saved scrub position, including empty gaps.


## Android version 8: reduced drawing resolution

Readers accept versions 1–8. Optional `animation.media.canvasScale` is a finite
positive uniform display scale up to 1 (default 1 for older files). Media width,
height, cadence, duration and encoded bytes retain their source meaning. The
canvas, raster tiles and image transforms store their new reduced coordinates.
Older readers reject version 8 instead of displaying a reduced video's placement
incorrectly. Native playback, preview, color sampling and export all apply this
scale; ordinary crop/expand leaves it unchanged. IDs and timeline timing are stable.

Disk-backed inactive cels retain the existing `animation/cels/.../*.png` layout.
Private animation working files are transient and never part of portable projects;
snapshot handles keep them alive until save/export finishes. Undo is not persisted.

## Version 9: edited media track

`animation.media.kind = "sequence"` stores an ordered `edit` clip array and an
`assets` object keyed by stable asset IDs. Each asset retains the prior media
metadata (`kind`, oriented dimensions, duration, frame rate); `image` is now a
supported asset kind. Files live at `assets/media/clips/<asset-id>.source`.
The reserved `original` asset retains `assets/media/timeline.source` when an
older single-source canvas becomes editable, preserving live source references
across atomic saves. Recursive sequences and unsafe asset IDs are rejected.

Each clip has stable `id`/`assetId`, a display `name`, `sourceInUs`, `durationUs`,
`transitionUs`, and ordered `keyframes`. Keyframes contain clip-local `timeUs`,
normalized canvas-relative `x`/`y`, fit-relative `scale`, degree `rotation`,
`opacity`, and outgoing `easing` (`LINEAR`, `SMOOTH`, `HOLD`). Splitting/trimming
shifts keys without discarding surrounding keys, so negative/local out-of-range
key times are valid and preserve the original interpolation curve. They are not
shown as editable diamonds outside the current clip window.

Incoming transitions overlap the previous clip; their length is at most half
of either clip. Duration is the sum of clip durations minus transitions. Limits:
1,000 clips, 1,000 assets, 1,000 keys per clip, 10,000 keys per track, 24 hours total. Video/GIF source
ranges must be in bounds; still images can hold longer than their default duration.
Source assets are retained after clip deletion so session undo survives saves.
Timeline undo/redo is bounded to 50 metadata revisions and is not serialized.

Drawing overlays remain in overall timeline time. A shorter edit can leave
existing drawings beyond the new end; version 9 preserves these cels and times
without rendering them until the timeline extends again. Frame-based animations
receive equivalent microsecond start/duration values when media is first added.
Versions 1–8 continue to load; older apps reject version 9 rather than silently
losing edits. Transfer uses the existing package size limits.

## Version 10: reflected images and interpolation

Readers accept versions 1–10. Image transforms (including animation cels) now
allow finite, nonzero signed `stretchX`/`stretchY`; a negative sign reflects that
source axis. Optional `filtered` defaults to true and selects bilinear sampling;
false selects nearest neighbor. Both fields are retained by save/export and
process replay. Old readers reject version 10 instead of misreading reflections.
The existing 17×17 rendering mesh is unchanged: 2×2/4×4/8×8 control grids and
perspective corner edits write into that mesh, so no control-grid state is saved.
Animation interpolation blends scale magnitudes and switches reflection signs
and filtering discretely at the midpoint, avoiding singular zero scales.

Process sidecars now write `TipStroke-process-3` and read versions 1–3. The new
header protects reflection/filter semantics from older replay readers; action
encoding is unchanged. Raster selection edits remain ordinary sparse tile
changes; their interactive meshes and original preview snapshots are transient.

## Version 11: layer blend modes

Raster and image layer records store an optional `blendMode` string using the stable
`LayerBlendMode` enum names (for example `NORMAL`, `MULTIPLY`, `COLOR_BURN`). Versions
1–10 and records without a mode load as `NORMAL`; unknown names fall back to `NORMAL`.
Older readers reject schema 11. Snapshot duplication, portable media export and
process-recording metadata preserve the mode. Raster tile pixels remain unmodified.
See [COLOR_FEATURES.md](COLOR_FEATURES.md) for supported modes and limitations.

### Schema 12: editable colorize generation inputs

Raster layers may carry optional `colorizeMask` version-1 metadata with stable
`lineArtId` and `hintsId` references, `gap` (0–4 analysis cells), `threshold`
(0.02–1), and a `transparentColor` ARGB integer. Both input layers remain ordinary
saved raster layers. The generated output tiles are always the painting source of
truth; opening a document does not run a solver. Older schema versions load with
no colorize metadata. Unknown mask versions fail explicitly. Archive exchange
preserves metadata. Missing referenced layers disable regeneration without deleting
existing output. Duplicating a whole set remaps references to duplicated input IDs;
duplicating only output shares its original inputs.

The iOS raster format introduced colorize masks in schema 4. A layer may store an
optional `colorizeMask` string encoded by the shared version-1 ColorizeMaskCodec.
It links stable UUIDs of ordinary saved line-art/hints layers. Generated pixels
remain authoritative. Missing inputs prevent regeneration without losing output;
duplicating an output preserves its input links. Apple files remain a distinct
format namespace from Android project manifests.

Android project archives can include `process-portable.tsr`. It carries the same committed steps as `process.tsr`, with Android brush commands rendered to lossless PNG tile patches for offline replay on iOS. The original command stream stays in the archive. Both use the existing recording size limit. Projects with older brush commands can still be exchanged when the companion is unavailable.

The iOS exporter includes its native journal in `ios-progress/` and, when it fits the Android recording limits, exports visual steps in the Android recording format. After importing an iOS recording, the Android recorder can start a new native recording from the current drawing.

**Drawing progress duration** · In the replay or gallery export, choose Playback → Custom duration for 1–3,600 whole seconds per drawing. The exporter maps the ordered steps onto 30 frames per second, sampling both endpoints for shorter clips and holding frames for longer clips. GIF delays use cumulative centisecond rounding. MP4 and numbered PNG sequences use the same frame totals. The saved steps have no reliable wall-clock timeline. This export option adds no recording work or metadata.

Local shared-editor progress files keep their frame names and can contain either legacy UTF-8 JSON or independently zlib-compressed JSON. The writer also packs the current replay checkpoint. Ordinary editable sketch files are unchanged. Repeated raster tiles use a content-derived filename and require an exact encoded-byte match for reuse. Package export expands local manifests to plain JSON for earlier readers and lets ZIP compress them.

Flutter editable packages can include `flutter-progress-v1/` in each drawing. It contains completed `frame-NNNNNN.json` steps, referenced tile and photo files under `current.tiles/`, and an optional `stopped.txt`. A blob referenced by several frames is stored once. On import Flutter rebuilds the writable checkpoint from the last completed frame, so the owner can continue recording. Original Apple and Android recordings keep their existing paths.


The standard image-layer mask represents the current frame when exporting an iOS drawing. Optional `ios-photo-masks/` retains distinct native masks by layer and frame. Android saves preserve these files and `ios-layer-settings.json` for subsequent transfer. Shared Android masks initialize the corresponding native frame masks during import.

Smudge and Color Push store sparse 64 × 64 RGBA color tiles in source coordinates. Each painted entry replaces RGB while keeping the original alpha, before masking, warping and cropping. The shared editor uses optional `photoRetouches` sets with a base entry and per-pose `retouchRef` references. Tiles share the attachment store with masks. Portable projects keep the unchanged source and add a sibling `mask-retouch/<index>.rgba` directory beside the layer mask folder. For frame overrides the directory is `ios-photo-masks/<layer>/<frame>-retouch`. Older readers can omit these edits.

Cropped photos use package schema 13 and native iOS schema 8. A photo pose can carry four crop corners in normalized coordinates after mesh deformation and before affine placement. Import places the entire image. Crop image takes the bounds of a canvas selection and replaces the crop window in one undoable edit. The original bytes, mesh and source-space erase mask remain editable. Uncropped documents continue to use their previous schemas.

After a save failure, both editors keep unsaved edits open, pause automatic save attempts and expose retry and explicit exit without saving. The last published revision remains available in the gallery.

An image cel can optionally set `coverageOnly` to true. On that frame the photo supplies
alpha to layers clipped to it while a separate paint cel displays the filtered result.
Drawings using this flag use package schema 14 and iOS schema 9 so older readers
can detect the feature. An absent flag displays the photo normally.

### Flutter page orientation

Each page uses the existing `galleryRotationQuarterTurns` field for its clockwise orientation (0–3, default 0). A 1600 × 900 sheet turned once displays and exports at 900 × 1600. Width, height, paint tiles, cel data and photo poses stay in the original coordinate system. The editor maps visible resize edges to that grid. Fit, reopening, previews and exports use the saved turn. All replay steps use the final page orientation, including imported recordings and steps from before the turn. Original recordings without a saved page use zero turns.

A gesture changes the camera while fingers move. Finishing in a different quarter-turn triggers the existing asynchronous save and reuses unchanged tile files. PNG export streams one tile row or column at a time. Ordinary animation writes directly into the oriented output frame. Video and drawing progress exports rotate the composed frame on a worker.

### Flutter editable copies

Importing an editable package in Flutter creates a separate project. Layer and frame IDs, the selected cel, exposure, shared backgrounds, image transforms, and page orientation survive editable package exchange. A one-frame animation retains its timing. Flutter reads the selected raster cel from its frame directory, with a fallback to ordinary layer tiles for older exchange writers.

Native drawing-process recordings and undo history stay with the original project. Flutter starts a new recording from the imported artwork. Exporting the edited copy as `.tipstroke` carries the artwork and timeline. Use drawing-progress video or frame-sequence export to share a Flutter recording.

### Linked animation colors

A shared raster layer may carry an opaque ARGB integer in `linkedColor`. Each cel stores its own sparse paint coverage, including brush opacity and antialiasing. The compositor uses the layer's RGB for every covered pixel. Editing this value is one undoable layer edit and does not materialize inactive cels. Layers without the field keep their stored pixel colors. Editable package export also writes the resolved RGB into the native PNG tiles so readers can display the drawing without interpreting the optional field.

## Local gallery history

Individual project package imports preserve a valid native modifiedAtMillis as the initial sketch modification time. Kotlin had no separate creation timestamp, so that edit is the earliest known date for these imports. A local created marker keeps that initial time across later edits. Existing drawings without this marker fall back to the earlier of the name file and artwork timestamps. The opened marker tracks entry into the editor separately. Duplication starts a fresh history. Sort direction, field and category grouping are optional organization.json fields and leave the manual order intact.

## Media and drawing timing

A video edit may contain gapsUs, a map from sequence clip ID to the empty time before that clip in microseconds. Missing entries mean contiguous playback. An incoming crossfade and a positive gap are mutually exclusive. Overlay starts stay absolute. The optional drawingEndUs keeps the timeline and exports long enough for drawing frames after the final clip. Both fields travel in editable projects and the working sketch. Earlier versions that ignore these fields may close gaps or truncate playback.

### Motion guides in shared editor projects

The optional timeline field `motionGuides` holds ordered takes. Each stores the source duration, placement (`at`), trim interval (`begin` inclusive and `end` exclusive), color, opacity, visibility, display style and samples. Times are integer microseconds. A sample is `[sourceTime, x, y, startsStroke]` in document coordinates. Interpolation stops at pen lifts. Trimming and repositioning preserve the source samples. Current contact, review cursor and uncommitted edits are transient.

Generated drawings use existing frame IDs for existing boundaries, new IDs for inserted boundaries and shared cel data when splitting held artwork. Video drawings use media timestamps. Ordinary drawings use project ticks and exposures. Guides are editor overlays and never enter raster composition or frame exports.
