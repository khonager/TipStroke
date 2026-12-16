# Roadmap

## NOW — local drawing workflow

Validate gallery creation/reopening, drag ordering and stacks, crash-resistant autosave, image export, configurable finger and stylus-button actions, low-latency stylus authoring, the experimental textured Pencil and pigment Airbrush, transparent erasing, sparse per-layer tile commits, bounded undo/redo, non-destructive image layers, and reference-device diagnostics.

Default-brush quality gate: no unintended stamp bands in smooth brushes, including
light pressure and enlarged views. Jetpack Soft spacing/flow has been adjusted;
a focused device check measured at most 4/255 residual alpha variation.
Wet/final visual comparison and sustained-stroke device profiling remain pending. Keep Airbrush as the default soft brush and evaluate renderer
consolidation only after visual and latency parity; see [Brush engine](BRUSH_ENGINE.md).

## Character creator and animation

The [character creator plan](CHARACTER_CREATOR.md) is a parallel priority. The shared canvas now supports character-specific layers, swaps, poses and copies. Next add editable attachment pivots and linked source artwork. Use a short recorded music-video shot to test pose and expression keys, occlusion, synchronized music and export. Reuse those parts for game animation and live avatars. Audio export remains a blocker for a finished music video.

## Brush research

Follow the [editable strokes plan](EDITABLE_STROKES.md) for the bounded session editor and device checks. Keep persisted stroke history deferred. Use the [fixed-size stress suite](BRUSH_ENGINE.md#brush-stress-tests) to find and address lag up through maximum size. Keep the main canvas shared across raster paint, SVG paths and future character instances. Explore mixed layers, resolution-independent distance fields, editable graphite, raised paint with adjustable light, animated water and fire, and local fluid simulation as separate experiments. Measure each against a normal drawing with the feature disabled before adopting it.

## Multiplatform migration

Continue the shared Flutter editor on Android and iOS, with the Android APK providing the Linux application. Use Kotlin and UIKit compatibility paths for original drawings and compare physical pen response on Android tablets and iPads. [Migration status](MULTIPLATFORM.md)

## NEXT

1. Recovery journaling/fsync, rename/duplicate gallery actions, and transferable project import/export.
2. Blend modes, custom/adaptive warp meshes, and tiled image pyramids for extremely large sources. Uniform/Freeform, perspective corner handles, Warp with 2×2/4×4/8×8 control grids, flips, Rotate 45°, Fit to canvas, interpolation choice, and session Reset are available for imported images and raster selections. Layer renaming, drag/pinch/twist, independent-axis stretch, local Push/Bulge/Pinch, optional snapping, and non-destructive image erasing are available. Photo compositing is manual; automatic subject blending and true 3D sphere projection are not implemented.
3. Image and raster-selection editing now share a compact icon toolbar; selection Move opens the full transform editor with Apply/Cancel. Selected raster pixels support Uniform/Freeform, Distort/Warp and local Push/Bulge/Pinch with native handles, sparse live preview, Apply/Cancel, interpolation choice, and grouped undo. Lasso/rectangle/ellipse selection and move are available for paint; image selections constrain non-destructive mask editing while whole images retain their own transforms.
4. Android shape-and-grain brush authoring, imported/drawn editable sources, native freehand testing, dynamics, portable texture packages, a dedicated library, and favorites limited by available dock space are available; see [Brush library](BRUSH_LIBRARY.md). Next: richer rendering such as wet mixing and dual brushes. Public publishing/popularity requires an explicit optional-network policy decision and a backend; it is not implemented.
5. Refine the initial animation workflow: physical-device profiling of long projects, live recording and MP4 encoding, richer cel manipulation, and more compact iconography after usability review. Disk-backed edited cels, worker decoding, whole-project resolution reduction and copy-on-write frame duplication are available. The separate frame/cel model, shared backgrounds, holds, onion skins, playback modes, live motion/line recording, and MP4/GIF/PNG-sequence export are in the first Android slice.
6. Extend [vector drawings](FLUTTER_LAB.md#vector-drawings) with mixed vector and raster layers, richer SVG support and constrained animation joints.

## Proposed comic workflow

[Comic projects](COMICS.md) describes a horizontal page desk in the shared Flutter editor, page-level storage for long books, and linked colors across pages. Scheduling is open.

## LATER

Additional brush families/effects, masks and blend modes, richer vector editing, advanced animation/export, Linux, iPad/iOS native input/rendering, and optional Windows/macOS clients.

## Drawing-process replay preview

Implemented: automatic bounded command recording for raster drawing, versioned/frozen brush replay, exact tile fallbacks for destructive edits, atomic sidecar persistence, native preview/scrubbing, GIF/MP4 export, and compatibility fixtures. Imported images, transforms, source-mask edits, and recovery from legacy image cutoffs are supported. Animation-frame editing and recovery from legacy animation cutoffs are supported. Remaining exclusions: resize continuation, retrospective filtering, per-sample playback, recording reset/pause controls, and accelerated backward seeking. Before expanding support, measure real Pencil/Ink/Airbrush sessions on the tablet and verify native rendering/export after dependency updates.

## Original iPhone and iPad editor

The native iOS target links shared Kotlin rules and Compose controls. Manual native
ports now include fill/smudge, pixel/shape tools, selections and affine transforms,
layer clipping/reference strokes/merge, editable custom stamps, source import/capture,
saved palettes, gallery thumbnails, bounded frame animation and GIF/MP4 export.
Simulator suites exercise the native editor on both device families. Physical
pen response still requires validation on hardware.

The shared Flutter editor now provides the source-backed image editor, warp
sessions, media and timeline controls, process replay and editable project
exchange on both platforms. The original iOS editor remains accessible for
opening existing drawings. [Migration scope and validation](FLUTTER_LAB.md)

### Source-backed media canvases (Android)

Implemented source-sized image/GIF/video canvases, local encoded source assets,
native video playback at 1×, free scrubbing, manually authored sparse drawing
intervals, independent drawing FPS/holds, project transfer, and smooth-video or
drawing-FPS merged silent exports. No video thumbnail churn during playback.

Follow-ups: physical-device playback/thermal profiling; audio passthrough;
sequential decode and GPU composition for faster export; exact variable-frame-rate
output timestamps; draggable drawing ranges and drawing-only
thumbnails; movable media layers; native iOS parity. GIF remains a CPU-decoded,
bounded preview. These follow-ups are not part of the current implementation.


### Longer Android projects and resolution reduction

Implemented disk-backed inactive animation cels, asynchronous spill of edited
frames with COW/revision protection, and 50%/25% whole-project raster reduction.
Cold histories are evicted; source image/video assets retain their quality.
The conservative simultaneous-layer limit remains resolution/device-dependent;
animation drawings use timeline cels rather than one layer per drawing.
Three minutes at 12 FPS is 2,160 drawings, within the existing 10,000-drawing limit.
This does not establish full-episode device performance. Remaining work includes
physical-tablet long-session profiling, audio support, faster sequential video
export, and scene/shot organization for larger productions.


### Single-track video edits (Android)

Implemented mixed photo/GIF/video tracks, split/trim/delete/duplicate/reorder,
photo duration, exact clip-relative seeking, transform/opacity keyframes with
three interpolation modes, overlapping crossfades, bounded timeline undo/redo,
versioned local persistence/transfer, and shared preview/export composition.
Drawing overlays remain attached to global timeline time. Audio, image morphing,
clip-linked drawing ranges, sequential/GPU preview performance, and native
iOS parity remain future work.

### Video drawing coverage direction (selected)

- Selected and implemented: a coverage strip beneath video thumbnails, with colored painted
  spans and hatched undrawn gaps, plus Next undrawn navigation. Derive coverage
  from actual cel content and hold duration, not just whether a frame entry exists.
- Alternative: thumbnail grid with drawn/blank badges; useful for frame-by-frame
  review but consumes more screen area and thumbnail decoding work.
- Combined: strip for navigation with an optional grid expanded on demand.

Keep timestamps as secondary details instead of the primary frame labels. The
coverage implementation handles erasing a cel back to empty and
shared backgrounds without marking an entire video as drawn.

### Color tooling inventory

Android now has native layer blend controls (17 modes) and five color-harmony
schemes. The sourced [color feature checklist](COLOR_FEATURES.md) tracks remaining
blend modes, palette management, layer color adjustments and color profiles;
these are not implied to be implemented by the picker or existing raster engine.
