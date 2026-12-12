# Product

TipStroke should feel like opening a sketchbook: the first meaningful action is putting down a mark. Android drawing quality and stylus latency outrank cross-platform reuse and visible feature count.

The product is raster-first, finite-canvas, local-first, account-free, ad-free, telemetry-free, and useful offline. The UI stays contextual and gesture-led rather than growing into a desktop graphics suite.

Drawing actions include **Resize canvas**. Drag an edge or corner of the on-canvas outline to add white paper or crop it, preview the result, then Apply or Cancel. The size readout updates in pixels; Reset restores the original bounds. Existing raster pixels retain their exact size and colors; added space is transparent layer content over the white canvas. Cropped pixels outside the new bounds are discarded, and raster stroke undo history is cleared. Placed images and animation cels follow the same integer canvas offset without changing image scale or frame timing. Canvas sides remain between 16 and 8192 px.

Drawing mode has no branded or full-width header. Slightly translucent controls are split into small edge clusters, keeping the top center and canvas center clear; expanded tools such as the color picker remain side-attached in landscape.

Tablet ergonomics remain authoritative. Compact phone windows adapt those same tools into a short command strip and bottom dock in portrait, and narrow left/right rails in landscape that move out of the way only while an active stroke approaches them, then return at stroke end; this is a layout adaptation, not a separate drawing engine or reduced document format. Touch drawing is an explicit mode for fingers and passive capacitive pens, with two-finger navigation retained.

The long-term differentiator is a hybrid document that can contain true raster and vector layers plus animation metadata. That future does not change the current painting rule: artwork committed to a raster layer is pixels, not an indefinitely replayed stroke list.

## Current slice

- Local gallery with named custom-size documents, generated thumbnails, drag ordering, named stacks, duplication, deletion, and reopening. New drawings offer screen-size and device-budgeted maximum square presets, Full HD and 4K, manga page and panel sizes, icon sizes, and 16–128 px pixel-art sizes. Custom sizes from 16 to 8192 px per side can be saved as named presets; any preset can be the default for future drawings. The initial default is the Max one-layer square preset. Each device sizes this preset from its viewport dimensions and a memory allowance for a fully painted layer.
- Versioned local project directories containing manifests, sparse paint tiles, and copied original image assets.
- Multiple named paint/image layers with content previews, long-press drag ordering, preview-only drag grouping, duplication, visibility, opacity, direct non-destructive image move/resize/rotation, and original-resolution image masks for erasing without flattening.
- PNG, JPEG, and WebP export through the layer compositor.
- Pencil, Ink, and Airbrush presets; transparent eraser; precise size/opacity controls; Wheel, Sliders, and Values color pickers with synchronized HEX/RGB/HSV entry; an adjustable palette clustered from the visible composite; a ten-color drawn-with history; and a compact Brush Studio for hardness, pressure response, and optional speed taper.
- Native stylus authoring and tile commits; configurable finger navigation, smudge, color pick, undo/redo, rotation lock, and diagnostics.
- Freehand lasso and rectangular selection on paint or image layers. Swiping layers right adds them to a multi-layer selection, allowing selected paint pixels and selected image layers to move together. The selection also constrains drawing and erasing. Image-layer selections constrain the source-resolution erase mask; whole images retain their separate non-destructive transform.

The first Android animation workflow now has time slots separate from layers, shared backgrounds, holds, frame duplication, onion skins, loop/ping-pong/once playback, live image-motion and line-reveal recording, and MP4/GIF/PNG-sequence export. The timeline is a compact contextual strip. Selected pixels support resize, rotation, and flips with a cancellable preview. Vectors, selected-pixel warp, filters, and blend modes remain absent.

Drawing progress is an automatic, local recording on Android canvases, including animation, including imported image layers. **Export → Drawing progress** opens native replay with play/pause, restart, scrubbing, recorded size, and MP4/GIF export. No video is generated during drawing. This first version records the full process, including undone work; it has no retrospective filtering. Older projects begin at their current artwork. In the shared editor, resizing adds a progress step. Replay and export center each earlier sheet inside the latest recorded dimensions, preserving its proportions. Opening a recording stopped by an older resize resumes from the current artwork. Recording stops at its storage/queue limits, with the reason shown in the replay dialog. Artwork editing remains available.

Photo reference editing is part of the drawing workflow: import separate image layers, move/rotate/resize/stretch them, optionally snap alignment, and use local Push/Bulge/Pinch to adjust proportions before tracing. Original photo bytes remain intact. Layer opacity and non-destructive erasing support manual reference composites. The photo toolbar appears only while editing a photo; **＋ Layer** always creates a paint layer immediately, with **Import** beside it.

Drawing progress follows edits across animation frames. Playback alone does not add recording steps. Existing recordings stopped by the earlier animation restriction resume with an explicit current-artwork checkpoint; previously unsaved steps cannot be reconstructed.

Gallery animation export offers Canvas / 50% / 25% output size and smooth-video /
drawing-FPS timing, matching editor export. It defaults to 50% to avoid forcing
large imported-video canvases through full-resolution encoding. Still images
continue to default to canvas size. Encoder size limits still apply.

Quick color controls have 2–16 spaces, configured in Colors. D/R switches between
adaptive drawing colors and exact recently drawn colors. Space count and source
are retained across launches; these slots are not editable saved swatches. The
separate saved palette holds up to 64 exact colors, with explicit save/remove
controls, independent of average-color changes. Existing eyedropper sampling of
paint and imported images feeds the current color, which can then be saved.

Gallery Reorder mode exposes Move earlier / Move later controls on both drawing
and stack cards. Inside a stack the controls reorder its drawings. Changes use
the same persisted gallery ordering as drag/drop, without requiring a long press.

Select drawings is a gallery mode: tap the existing thumbnail cards to toggle
checkmarks, enter stacks without losing selected drawings, then export the
selection. Select visible selects the current gallery/stack. The export dialog
only chooses format/options and no longer duplicates the gallery as a name list.

Imported-video timelines show a coverage strip: colored intervals contain drawing
content and hatched intervals are undrawn. Next undrawn skips forward by at least
one drawing-grid step, skips painted holds, and wraps to the first gap. Empty
new cels and fully erased cels do not count as painted; shared backgrounds are
excluded. Content checks run on a worker, one cel lease at a time, and cache by
cel revision. Navigation waits for those checks rather than treating unchecked
cels as confirmed gaps. Drawing chips use painted/empty labels; timestamps remain
in accessibility descriptions and the source-time readout.

Animations open with their timeline visible by default, including hand-drawn
animations. Opening/closing the animation panel is remembered per drawing on the
device, so reopening respects the user's last manual choice. This editor preference
does not change artwork, animation timing, or the portable project format.

Timelines default to compact controls. Hand-drawn animation keeps a single frame
strip; import and the optional scrubber live in its menu. Video keeps playback,
time, Next undrawn, and a thin coverage strip visible; Expand timeline reveals
clip editing, drawing chips, and hold controls. Collapse restores canvas space.

The Android gallery uses one TipStroke headline and a single scrollable action
row for new drawing, settings, media/project import, reorder, and selection.
Actions are icons with delayed hover labels and accessible action names; the
separate branded top bar has been removed.

Tablet brush size and opacity use equal-length vertical tracks stacked along the edge in both orientations.

Quick colors appear beside the color control in two compact rows. The shelf grows with its contents. The color picker switches between recent and most-used drawing colors.
