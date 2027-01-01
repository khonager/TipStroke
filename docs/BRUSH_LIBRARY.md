# Tip creation, selection, and sharing

**Procreate** · Choose **Manage library → Import tip or pack** for a .brush, .brushset or ZIP collection. Review embedded sources before importing. [Compatibility and reference checks](PROCREATE_BRUSHES.md) explain which settings need adjustment.

## Dual brush

In the Tip Library choose **Create tip → Start from tip** for the primary, then **Dual brush → Add second tip**. Search the visible library and select the second tip. Use **Show sample stroke** or draw in the pad as you choose a mode under **Combine masks**. Change primary settings in the outer Studio. **Edit secondary stamp** opens a copy of the mask. Done applies that copy to the draft. Replace or remove the second component and undo changes using the Studio arrows. Give the pair a name and choose Done to save it as an ordinary editable tip. Neither original changes during creation. When editing an existing tip, Done updates it. Use Save as new tip to keep a separate copy.

**Independent spacing** is on for new pairs. Edit the spacing inside **Edit secondary stamp** to place mask marks closer together or farther apart. Choose Multiply to see gaps. Turn the switch off to align each mask with its primary impression as in earlier saved pairs.

Stamp dynamics include **Spacing jitter**, **Spacing at speed** and **Spacing under pressure**. Positive response increases the next interval and negative response closes it. For the second tip these require independent spacing. **Pressure release taper** and **Pressure release fade** reduce width and opacity by the drop from peak pressure at stamp positions. They also respond mid-stroke. Lifting abruptly without easing pressure does not change the tail.

Stamp tips preserve their shape and grain. Ink, line, pencil and airbrush tips convert to stamp footprints with shared pressure and nib controls. Continuous strokes, tilt shading and soft particles can differ. The second tip controls coverage only. Pixel, bubble, glass, fur, fire and already combined tips cannot serve as secondary masks. [Rendering details](PROCREATE_BRUSHES.md#combined-stamps) and [creation tests](../test/dual_tip_test.dart) cover these limits.

## Imported groups and cleanup

The shared Flutter library has no fixed count limit for custom tips or groups.
Import up to 200 tips per file, with a 32 MiB file limit. Split larger sets
in Procreate and choose **Import tip or pack** for each file. For a ZIP,
the limit applies across all nested sets. A named group holds up to 200 tips
for pack exchange. Favorites and comparison runs also have separate 200-tip
limits. None of these requires deleting earlier imports.

The editor reads existing Flutter `brushes.json` files in place. It streams
JSON in a background isolate, shares repeated encoded mask strings on load
and flushes a temporary file before replacing the saved copy. Search builds
visible previews on demand. The library still holds decoded tips in memory
and writes a full snapshot on save. Large textures increase RAM and disk use.

Each file import creates a separate group. Repeated names get a number.
ZIPs with several sets use separate rows for the sets. Import the source or
its converted pack once to avoid duplicate copies.

In **Manage tips**, hold a group name and release to select it. Tap other
group names to select more, or hold and drag a name onto another group to
reorder. Removing multiple groups always keeps the tips. Tap individual
tips and use **Add or move tips** to choose a destination. Move removes
each tip from the row where you selected it, preserving other memberships.
Built-in tips can move but cannot be deleted.

For a single group, tap the trash icon. Keep all tips with **Remove
group only**, or confirm deletion of the group and its exclusive custom tips.
Built-ins and tips shared with other groups stay in the library. To delete
specific custom tips across groups and favorites, choose **Manage tips**,
tap individual tips or select a whole row, then review the count and confirm.
Use **Undo** immediately before making other library changes. Existing painted
strokes retain their brush data.

## Fur and Fire

Find **Fur** and **Fire** in Experimental, or choose **Advanced → Effects** in Create tip. [Compare the tablet strokes](fur-fire-tablet.webp) on light and dark paper. The final row shows the older Fire stamp.

- Start with **Fox** and stroke in the direction the hair grows. Press to widen the coat. Layer **Velvet** for dense short fur, **Silk** for long guard hairs or **Wool** for curls. Tune length, density, curl, thickness and tone variation. A tap leaves an upright tuft.
- Draw the base of **Bonfire** across the page. Fire rises toward the top of the document. **Blue gas** burns low and **Wildfire** reaches higher. Change height, density, turbulence, width and sparks. All three recipes follow the color picker, including their glow.

The **All** view groups related factory tips under Pencil, Ink, Airbrush, Calligraphy, Manga dots, Manga hatching, Glass and Fire. Open the main tip and swipe through Configurations to load a variant's factory settings. Some family presets also change the engine. Search by the original name for an independently tuned version. Saved pins, favorites, custom groups and custom tips remain independent. New docks use Stamp in the former Hard airbrush slot.

## Configurations

In Tip Studio, swipe the configuration row and tap a recipe. The test pad replays with the new settings while visible sliders animate to their values. Adjust a slider to customize, select Original to return to the opening settings or Cancel to discard edits. Done applies to the current tip. Save as new tip keeps the original and creates an independent copy in Custom that you can pin and share. Other custom tips of the same engine and mode appear after Original and apply their full settings.

Pencil, Airbrush, shape and grain, line and ink tips have starting recipes. Experimental → Glass offers Clear glass, Soap, Water, Chrome and Gel. Change body opacity, rim, highlights, reflection width, lighting and curvature independently.

Fire and Glass finishes use your current ink. Tap **Main ink** to open the picker. Fire lets you color the glow, core and sparks separately. Glass lets you color the rim and highlight. Each accent starts on **Auto**. Choose a color to override it for this tip, or tap the reset arrow to restore Auto. Custom accents travel with shared tips and stay in place when switching between recipes of the same style.

In Tip Studio, tap a **Suggested ink colors** swatch to preview it on the test pad. Done applies it as your drawing color, and Cancel keeps the previous ink. Saved tints from older tips appear as suggestions. Swatches are hidden for erasers, pin assignment and linked-color layers.

**Library → Experimental** has three Soft Spray experiments. Original runs the tiled painter, CPU coverage accumulates opacity in a separate plane, and Shader runs the fragment program. Each opens a separate practice pad inside Tip Lab. Switch versions to draw independently. Each keeps its last gesture until you leave. The editing canvas still uses the original renderer.

Open Tip Lab from Library actions or a tip's options. Select A/B for shared input. The menus below the results for library tips let you favorite, hide and organize them. Use custom groups to mark similar or unsuitable tips. Pick two tips and drag the A/B slider to inspect the same stroke. Soft · Original, Soft · CPU and Soft · Shader use factory Jetpack Soft. The regular Soft Spray entry uses your own tuning. The paper button switches ink and background together. Copy the report to keep results before changing the comparison.

## Tip Studio in the shared editor

Creating, duplicating and editing a tip opens a full-screen workspace. Tap the selected tip again in the expanded library to edit its settings. On a wide screen the drawing pad sits beside the settings. On a phone the pad stays above them. Draw on the pad to replace the example. Your trial strokes replay as you change values or rotate the device. They never enter your artwork or Undo history.

Tap the adjustment icon between Size and Opacity for Quick Adjust. Pin sliders in Studio to choose what appears here for this tip. Adjustments apply immediately. **Open Tip Studio** continues from those values. Both panels provide Undo and Redo for settings. Each drag counts as one adjustment. The pad has its own Undo for test strokes.

Open **Library → Create tip** for a continuous round nib. **Start from tip** searches factory defaults and custom brushes by name. Start from any drawing tip, or duplicate an existing tip in the grouped library. The editor keeps the new tip’s name and description when you change the starting point.

**Advanced** expands the list in place. Blue markers identify the controls it reveals. **Advanced only** filters to those controls. **Edited** marks differences from the starting values. Tap the controls icon to choose which available settings always appear, then **Apply**. Use **Done** to keep your layout and brush settings.

When a choice changes the list, the selected control stays in place where the scroll bounds allow. Blue arrows identify related controls. Tap the counts below the choice to see which controls were added, hidden or changed. **Effects → None** returns to the drawing tip used before trying an effect during this Studio session.

- **Build up across strokes** sits below **Opacity** for drawing tips that support texture. Leave it on for shading in layers. Turn it off to keep the strongest coverage of the same colour when you lift the pen and pass over a patch again. Greater pressure can still make a stronger mark. Ink's separate **Build up within a stroke** option controls individual impressions while layering is enabled.
- For a crisp outline with a pencil texture, start with **Ink**, choose **Texture → Graphite**, select **Canvas**, and try **Texture depth** around 40%. Leave **Opacity** at 100% and switch off **Build up across strokes**. To keep the same density with a light touch, set **Advanced → Light-pressure opacity** to 100%. Saving the project preserves this behaviour even over a painted area on the same layer. [Compare one pass, five passes and intersections at five sizes](graphite-coverage.png).
- **Texture** shows reusable patterns. Tap **All** to see textures from your other brushes. **New** lets you import an image or draw one. Depth, scale and positioning belong to the tip. **Canvas** aligns overlapping marks to the paper. **Stroke start** shifts the pattern to the pen-down point. **Follow path** turns it with your stroke. Separate stamps can also repeat the pattern from each stamp.
- **Placement** controls whether the tip draws a **Line** or makes **Stamps**. Stamps reveal spacing. Shape, tilt shading, pixel grid and effects change the relevant controls automatically.
- **Link sliders** lets you capture two sets of values, name the resulting slider and pin it to Quick Adjust. For example, link opacity and texture depth for a range of pencil finishes.

**Done** keeps the draft. **Cancel** restores the starting tip. **Reset tip** restores its default. **Save as new tip** keeps both versions. **Test tip performance** measures the current draft, including its size.

### Drawing tips

Round replaces Direct round and Stabilized round as the default. Use Tip Studio to adjust stabilization. Older saved nib choices use Ink for Pressure pen, Calligraphy for Chisel and Pencil for Tilt shader. Use Pencil for sketching and tilt shading. Existing library selections and their tuning take precedence. Historical stroke data and the dedicated icon editor can still use the original rendering modes.

### Editable starter groups

In the expanded Tip library, use the funnel beside Search to filter by origin. Select any combination of **Default**, **Imported** and **My tips**. A coral dot indicates an active filter. Older entries without reliable origin information appear under **Unknown**. Show origin marks adds an icon to each tip and labels groups with a single origin. The filter also applies to searches. The dock, active tip and saved groups stay intact. Group management shows all members.

A new copy belongs to My tips. Imported tips keep their origin through edits. Opening a shared pack creates imported entries on the receiving shelf. The origin, filter and marks stay local to your library.

In the expanded Tip library, open the folder and choose **Manage tips** to create, rename and arrange groups or choose their tips. Use the pin icon to pin rows, unpin them or drag their handles. Preview strokes remain visible until you apply or cancel. The starting collection includes Pens & Pencils, Light & Fire, Airbrushes, Digital, Manga, Textures & Stamps, Nature & Weather, Glass & Bubbles, and Paint. Each uses the same controls as a group you create.

An upgrade adds missing groups once and keeps existing groups in their original order. **Remove group only** leaves its tips in the library. **Add a default group** restores a fresh copy without replacing your edits.

### Paint

Start a stroke on the active layer, drag it through another color and lift to
reload. **Loaded Round** lays down a strong base. **Flat Bristle** turns with
the stroke to leave tracks. **Watercolor Wash** adds a soft transparent layer.
**Color Mixer** starts with very little paint and picks up pigment from the
active layer. The library shows strokes on clear pixels. Try the mixer on
existing marks to see its full effect.

Open **Edit tip → Advanced → Wet paint reservoir** to adjust dilution, charge,
attack, pickup, grade and wetness jitter. The four tips use procedural shapes
and ordinary editable settings. No source files are required.

On upgrade, a name collision creates a numbered Paint group. With automatic
groups pinned, Paint starts in the full library to preserve their dock slots.
Use Manage tips to pin it. Removing it is remembered.

### Sort and hide tips on this device

Tap a dock preview to equip its tip. Tap the active preview again to open its group. While the picker is open, tapping another preview switches groups immediately. The group shows six slots per page. Swipe left or right to browse. Each group starts on page one when the drawing opens and remembers its page until you leave the editor. Tap a tip to make it the group’s default and dock preview. The picker stays open.

Choosing a drawing tip in the full library brings its dock preview fully into view. The strip moves only as far as needed. An unpinned group uses the current-tip slot. Swiping the strip takes over without changing the selection or pin order. **Aa** remembers whether to label the previews in both the full library and the six-tip popup.

Tap a named group’s chevron to expand the picker. Each visible group keeps its own row in dock order. Swipe vertically between groups and horizontally within a group. **Aa** shows names. A long selected name scrolls, and the footer shows its full name. Tap the selected tip again in the expanded view to adjust it. Tap a group title to rename it.

Hold a tip and drag it to its new position. Within a group it takes the destination slot. Drop it on a tip in another group to insert it before that tip, or on the group heading or empty space to append it. Moving the selected tip makes it the destination group’s default. Unpinned groups stay in the library. Tips outside all groups appear under Ungrouped.

The folder menu applies to the selected tip and group. Use **Manage tips → Groups for active tip** to include the same tip in several groups. **Duplicate and edit** opens Tip Studio and saves the copy in the current group if there is room. Use the folder to import a tip or pack, export the active group, share or export a single tip, change favorites and run performance tests.

In Search, open **Filter tips** to narrow results to Favorites, Custom or Experimental. A matching tip appears once even when several groups contain it. Closing search restores the previous rows.

Open the folder and choose **Hide tip**. Use **Hidden tips** to select tips and tap **Show tips** to restore them with their settings, favorites and groups. You can delete custom tips after confirmation. Use **Compare tips** in Tip Studio to test a draft against a saved tip and return to the same test pad. The folder also opens **Test visible tips**, **Test tip performance** and **Test default tips**.

### Experimental

Choose **Experimental** in the full library. These 28
presets are editable in Tip Studio. They also appear in All and leave
custom slots, pins and user categories intact. If a user already has an
Experimental category, the built-in section reads **Experimental (built-in)**.

- Try Needle Flex, Graphite Block, Vellum, Poster Nib and Carbon Dust for
  pressure, tilt and particle behavior.
- Split Reed, Dry Rake, Sashiko, Fishbone and Echo Rings use custom stamp
  shapes. Change spacing to separate the marks or overlap them.
- Wave Screen and Diamond Mesh repeat a texture in document coordinates.
  Lift the pen and start again to see the pattern stay aligned.
- Try Stardust over a dark wash. Tea Leaves and Confetti vary the selected
  hue, so choose a saturated color to see the effect.

The effects brushes use your selected color. These are paint strokes with
editable shapes, grain and dynamics. They do not simulate fluids or emit light.

- For water, paint a deep blue base and brush pale cyan **Water Light** across
  it. Tap **Rain Ripples** on the surface. Use **Sea Foam** at a wave crest
  and tap **Bubbles** below it. Drag to stretch a single soap bubble along
  an open path. Pressure controls its diameter. For custom tips that join
  the ends on lift, Tip Studio still offers **Bubble outline**.
- Draw **Liquid Glass** as an open path. Pressure changes the width of one
  continuous ribbon. A tap with either glass brush places a round drop.
  Try near-white over dark paint to see the directional reflections.
- Draw **Fire** sideways in orange. Make a smaller yellow pass at the base,
  then add **Embers** and a low-opacity **Smoke** stroke above the flames.
- Sweep **Driving Rain** across the sky, tap **Lightning** for individual
  bolts or scatter **Snowflakes**. Try **Aurora** in green and **Star Trail**
  in violet over a dark background.

From the repository root, run `python3 tool/build_experimental_brushes.py` to
regenerate the bundled pack. Run
`flutter test tool/experimental_brushes_test.dart -r expanded` to measure
the median of five CPU paint p95 runs per brush. Set `TIPSTROKE_SAMPLES`
to a directory to also write one transparent stroke PNG per preset.

## Original Android editor

Hold a dock swatch and choose **Library**. The library has All tips,
Jetpack Ink, My tips, and Favorites sections, stroke previews, search, import, and
**Create tip**. Tip selection is independent of the adjustment controls.

The library uses one column on narrow phones and a responsive grid of at least
280 dp-wide cards on larger windows, capped at 1040 dp overall. A small title/action
bar stays visible; filters, search, and status messages scroll with the cards so
short landscape windows retain room for complete previews. Cards show an 80 dp
stroke preview, pinning, use, and edit/customize actions. More actions expands
sharing, export, duplicate/delete, description, and favorite reordering inline.
The preview itself selects the tip. All card content remains scrollable at large
font sizes and in split windows.

The folder icon beside the filters opens all brush categories. Create an empty group, choose its brushes, rename it, change dock visibility or reorder it by dragging in Arrange categories. Removing a category keeps its brushes.

The import icon beside the library filters opens a tip or pack. Importing a named pack opens its category and clears the previous search so its brushes are visible. Large pack decoding runs off the drawing UI thread.

Pixel pencil, Pixel line and Dither are in the Digital starter group. Tap the selected tip again in the expanded library to open full-screen Tip Studio. This works for drawing and erasing. Hold a dock tip for Size and Opacity, or tap **Adjust tip** between them for presets, stabilization and **Open Tip Studio**.

The three built-in pixel tips share 1–32 px size and opacity while using Pixel. Each remembers its own mode and stabilization. Copies have independent controls. Erasers have separate settings. Switching a stock pixel tip to another engine keeps its library identity and saves the chosen engine. **Reset tip** returns to the factory pixel mode.

The dock and chooser show pixel-rendered samples that reflect shared pixel size and opacity. The library uses the current ink color. The small swatches compress 1–32 px into six thicknesses so each path stays legible. Dither shows three adjoining strokes to reveal its checkerboard. Use the center stamp for actual size at the current zoom.

You can find stock brushes by searching for their author, TipStroke. Imported tips retain their supplied author.

Saving a created or edited tip equips it for drawing and keeps the library open. Opening the library from a dock slot also assigns the saved tip to that slot.

In the Flutter library, open the group and choose **Export [group] pack** from the library menu. Each named group holds up to 200 tips. Importing another file with the same name creates a numbered group.

## Original tips

Create tip offers **Custom tip** (the existing shape-and-grain creator) and
**Jetpack Ink tip** (Ink Studio). Custom tip starts an independent shape-and-grain
definition rather than copying Pencil, Ink, or Airbrush. Its native raster renderer lays down a sequence of stamps. The three
legacy tips remain available; Customize retains their existing editor and
**Design with shape & grain** converts a copy to the new renderer.

Tip Studio has six sections:

- **About:** name, creator, description/sharing terms, size, and opacity.
- **Shape:** round, square, oval, bristles, or an imported/drawn image; edge hardness
  for procedural shapes; aspect ratio, rotation, direction following, rotation
  randomness, and multiple stamps per step.
- **Grain:** none, noise, paper, lines, or an imported/drawn image; depth, scale, and
  placement fixed to canvas coordinates or moving with each stamp.
- **Stroke path:** real stamp spacing, position scatter, flow, start taper, and
  fade-out distance. Flow accumulates where stamps overlap.
- **Dynamics:** pressure size/opacity curves, speed taper, tilt size boost, and
  size/opacity randomness.
- **Color:** per-stamp hue and saturation randomness based on the canvas color.

Image sources can be imported, painted, erased, inverted, and rotated. The source
pad can edit an existing imported or drawn source. White represents coverage and
black represents no paint. Transparent input images use their alpha channel;
opaque images use luminance. Import checks encoded size (16 MiB) and dimensions
(up to 16,384 on either axis), downsamples before allocation, and letterboxes into
a 256 × 256 source. Sources are embedded in the shared tip, with no path/URI
references or external downloads.

The native drawing pad accepts finger/stylus input and lets users clear or generate
a pressure/tilt sample. Changes redraw the existing test strokes with the current
settings. It retains at most 16 strokes of 2,048 samples and a 1,600 × 600 preview
bitmap. Pointer samples remain in native views and do not become Compose state.
Save and use atomically saves the draft and selects its dynamics; Cancel discards
only the draft. Editing a saved tip does not change already-painted artwork.

This is an extensible stamp renderer, not full Procreate parity. Wet pigment
mixing, dual-tip blending, arbitrary shader/code execution, and Procreate
`.brush`/`.brushset` compatibility are not implemented. Legacy stabilization is
still reserved; the custom editor does not expose an ineffective smoothing slider.

Reference: [Procreate Brush Studio settings](https://help.procreate.com/procreate/handbook/brushes/brush-studio-settings)
uses shape, grain, and stroke-path controls; the native implementation and source
assets here are TipStroke's own.

## Jetpack Ink comparison tips

The **Jetpack Ink** category contains Round, Stamp, Textured Graphite and Soft Spray,
plus saved Ink definitions. The shared renderer uses the original IDs. Search also
recognizes Jetpack Round, Jetpack Stamp, Jetpack Graphite and Jetpack Soft.

**Create tip → Jetpack Ink tip** opens Ink Studio with About, Tip, Stroke, and
Dynamics sections. Controls cover solid/graphite/soft texture, aspect, roundness,
angle, continuous or separate stamps, spacing, overlapping buildup, flow,
smoothing, pressure size/opacity, tilt size, and speed taper. Accumulating tips require
separate stamps; soft texture and pressure opacity imply overlapping buildup.
The live pad uses the canvas's native Ink authoring surface. Changing a setting
clears the pad; Sample draws a pressure/tilt test. Save, customize, duplicate,
favorite, import, and export use the same local library as other tips.

These are comparison brushes, not automatic conversions of existing tips.
Soft Spray is an accumulating textured spray, with a different appearance from
the original Airbrush's single blurred silhouette. Erasing retains the existing
raster eraser. Imported image sources, scatter, and color jitter remain in the
Custom tip creator. iOS integration is deferred; no cross-platform input path is
introduced.

## Favorites and pinned groups

The shared editor preserves earlier Flutter custom tips, settings, reset values, favorites and library order. Deleting a custom tip persists across reopening.

Use the pin icon in the expanded library. Each pinned group has one preview. Tap **Unpin all** and then **Apply** to clear the toolbar while retaining the current tip. Old individual pins and their replacement history are ignored. Saved groups, favorites, defaults and group visibility carry over.

Choose **Create tip** in the folder to start a new draft in Tip Studio. Draw in the test pad to try pressure, tilt and ink. Clear empties the pad and Sample restores the pressure example. Done adds a personal tip and Cancel discards the draft.

Use **Duplicate and edit** to customize a copy, or **Edit tip** to change a custom brush. Brush Studio saves its name, author, description and tip settings together. Size and opacity response exponents independently control how quickly pressure reaches the tip’s full strength. Done and Cancel stay beside the stroke preview while scrolling. Cancel discards the edits. For a newly created or duplicated personal tip, select **Use these settings as my default** before Done to change what Reset brush restores. The eraser keeps its own adjustments.

The shared Pencil uses the native contact size and tilt response. **Point size** adjusts the upright width. Tilting the Pencil widens the contact in both directions and reduces how much pressure affects its width. **Graphite grain** controls how strongly the paper texture shows through when shading.

In Flutter Brush Studio, stamp tips have separate shape and grain controls. Import a picture or draw the source directly. White applies the tip and black cuts it away. Transparent images use alpha coverage, while opaque images use brightness. Each source can be inverted or rotated clockwise. The preview reflects the edited tip and a shared brush file includes both sources.


Use **Share tip** to send an editable `.tipbrush` through the system share sheet. **Export tip** saves the same file to Files. Deleting a custom tip keeps its painted strokes and updates the group preview.

**Favorites**, **Recent**, **Most used**, **Custom** and **Experimental** fill automatically. They start unpinned and appear when they contain visible tips. Drawing and erasing have separate usage lists, current tips, adjustments and page memory. Tap the eraser again to browse the same library. A single finger tap outside closes the picker. Pen strokes and navigation gestures leave it open.

On portrait tablets, tip slots span 54 logical pixels along the dock. The preview fits inside the rotated button, leaving a gap between adjacent marks. Phone and landscape slot sizes stay unchanged.

A smaller window shows the leading swatches. The rest return in order when space permits.
If you move a tip to another slot, its former slot restores its most recent available tip,
then falls back to the first unused starter brush. New docks start with Ink, Pencil,
Airbrush (soft), Hard airbrush and Calligraphy. Existing pins keep their order.

Tap Eraser to erase. Tap the active eraser to pick its independently remembered tip.
Hold Eraser to open its Size and Opacity sliders and see the current value in
the Eraser button. Pixel erasers remember their own adjustments once tuned.
Picking a drawing shortcut returns to painting. The chevron opens search, creation, import, export and advanced editing.

## Visual controls and endpoint previews

Tip actions use icons with accessible names. Hover with a supported stylus or mouse
for 650 ms to see the name next to the vertical dock, or above horizontal controls.
Leaving cancels the pending label; touch users can hold an icon to show it for two
seconds. Popup labels stay within the window. Library entries retain readable tip
names, and section tabs and setting labels remain text.

Favorites, library entries, and both ends of creator/adjustment sliders render a
representative stroke through `BrushStrokePreviewView` and the native raster
painter. Custom image shape and grain sources use the same path as painted strokes.
The sample varies pressure, speed, and tilt, including tilt for custom stamp tips.
A fixed 400 × 160 document-space sample makes texture and dynamics independent of
screen density. Small grained swatches sample the stroke at higher resolution
and average it down so sparse dots remain visible in folder cells. Android draws
the cached bitmap at its measured pixel dimensions on every display. Each view
caches only its output-sized bitmap and invalidates it
when its preset, color, opacity, rendering mode, or dimensions change.

Slider endpoints are pure copies of the current definition at that control's
minimum/maximum. They never modify the draft. The size slider uses the actual size. Other thumbnails use a common display size
to make texture and dynamics legible. Toolbar and picker thumbnails leave room
for the tip footprint at both ends, including in the dock.
A shared blue sample makes hue/saturation changes visible. Equal-looking endpoints
are possible: rotation of a round shape or grain controls with grain disabled do
not change the result. Hover, hold, or tap an endpoint to read its value. The native
test pad remains available for evaluating longer strokes and actual pen input.

Use the image-plus icon in **Shape** or **Grain** to import a source, or the drawing
icon to paint/edit one. Invert and rotate appear when an image source exists.
The checkmark applies the source; the close icon cancels that source edit.

## Native rendering and replay

`BrushPreset.stamp` supplies the new tip definition, with platform-independent,
immutable coverage sources in `:core`. `StampPath` samples arc length with a
one-document-pixel minimum step, carrying spacing and deterministic randomness
across event batches. Each update renders only new stamps. Android paints freehand stamps
directly into intersecting 256 px raster tiles during input. Undo is one bounded
sparse transaction, and cancellation restores the before snapshots.

The stamp renderer composites a shape mask and a repeating grain mask in document
coordinates, with bounded size, tilt, scatter, and count. Extremely large corrupt
input jumps are bounded to 8,192 path steps per segment. Blank faded stamps do not
allocate tiles. The live pixels become the permanent stroke on lift. Custom paint is
recorded as exact sparse patches using the existing replay format; the frozen v1
tip renderer is not changed, and its codec refuses custom tip commands.

## Format and storage

`.tipbrush` JSON uses `format: "tipstroke-brush"`, package `version: 2`, and tip
`schemaVersion: 3` or `4` for shape-and-grain tips. Jetpack Ink definitions use
package `version: 3`, tip `schemaVersion: 4`, and an `ink` object instead of
`stamp`; older readers reject them rather than silently changing the brush. The optional `stamp` object contains the
parameters and source images as bounded base64 coverage bytes with dimensions.
Existing package v1 / tip schema 2 files still import as legacy presets. Unknown
versions, invalid ranges/enums, missing image sources, and oversized/invalid source
data fail without modifying the library. Pressure curves end at 1 to match the
canvas controls.

Packages are capped at 512 KiB; names at 60 characters, author at 80, description
at 1,000. The retired Android store `files/brush-library.json` held at most 200 presets and 32 MiB, using
AtomicFile replacement. Parsing and file IO run off the input thread. A failed
load preserves the file and disables mutations. Shared attachments use a dedicated
FileProvider cache directory bounded to 20 recent files. Imports always receive a
new local ID, never overwrite presets, and include both custom sources.

The artwork document schema, sparse raster tile format, and frozen replay v1
algorithms are unchanged. iOS and desktop do not gain this editor in this change.
Public publishing, rankings, and a network-backed community store remain outside
the current no-network policy. The library includes actual bundled and local
tips, with no fabricated popularity or publisher verification.


Native previews in the advanced library and slider endpoints inherit the
current canvas drawing color, including changes from the color picker or eyedropper.
Selection changes highlight the cell without replacing the stroke color. Native
preview caches invalidate on color changes; contrasting neutral backdrops keep
both light and dark tips visible. Live native stroke previews use the same color.


On short landscape windows, Ink Studio places the native comparison pad beside
scrolling settings, with Cancel/Save in the header. Portrait keeps the pad above
the settings. The pad preserves its viewport aspect ratio within a 1600 × 600
limit and fits its document to the available space, avoiding a flattened strip.

Ink Studio automatically redraws its sample 180 ms after an adjustment settles,
and on opening/resizing. Clear cancels a queued sample. Sample render time is
measured on the device and explicitly describes only the small preview; it is
not a full-canvas latency rating. Dense overlapping stamps show a cost warning
and a “Try wider spacing” action (.12 tip widths), which deliberately changes
the preview so the user can judge the appearance. Existing saved tip values are
preserved. Full-canvas tablet benchmarks still show unacceptable latency for
some tips; the creator does not certify them as fluid.

The picker and pinned shortcuts show white pressure strokes on charcoal, rendered with the native brush engine. The stroke broadens in the middle and tapers at the ends. The selected name uses the accent color and favorites have a star.

### Custom categories and packs

The library's **Categories** control creates, renames, removes, and orders named categories. A tip's **More → Categories** control adds it to any number of groups, including built-in tips. Select a category and drag its tips to arrange the pack. Removing a category leaves its tips intact; deleting a custom tip removes its memberships.

**Export [category] pack** writes an ordered `.tipbrushpack` JSON file (`tipstroke-brush-pack`, version 1), including each tip's settings, attribution, and embedded shape/grain textures. Import accepts both packs and existing `.tipbrush` files. Packs are fully validated before saving; imported tips receive new IDs and a new category, preserving existing tips. The retired Android editor limited the library to 64 categories and 200 custom tips. [Current Flutter limits](#imported-groups-and-cleanup) apply per group and file. Category order and membership are local preferences, separate from drawing data. Pack reads/writes and library persistence run off the input thread.

Tips can be held and dragged to reorder. A floating stroke preview follows the pointer, with an insertion marker at the destination and edge scrolling for longer libraries. All tips, Ink and My tips share a persisted library order; categories and Favorites keep their own persisted order. Search filters preserve the relative order of hidden tips.

Library cards show edit, category, export, share and (for custom tips) duplicate/delete actions directly below the stroke preview. Cards do not expand; actions wrap on narrow screens. Tap the preview to use a tip.

## Group membership

Open **Tips → Groups** to search the directory. Tap a name to browse its members, or
**Edit** to rename the group, add or remove tips, and change their order. Done saves the
draft. Removing only the group keeps its tips and favorites. The tip menu's **Manage tips → Groups for active tip**
changes one tip's membership across multiple groups.

## Manga tips

The Manga shelf includes 10/30/50% dot tones, hatching, crosshatching, and parallel
shading. These are ordinary shared stamp presets with embedded canvas-anchored grain
textures, so export/import needs no new schema. Use a selection or Paint inside to
limit shading; keep opacity at 100% for crisp dots. Size controls brush coverage,
while Grain scale controls pattern spacing. Scaling finished tone artwork can cause
moiré; choose tone spacing at the intended output resolution.

iOS **Drawing tools → Manga tips** exposes all six shared presets with usage guidance. The
native stamp adapter uses nearest-neighbor pattern sampling for crisp tones;
canvas-anchored grain keeps separate strokes registered.

## Brush settings and defaults

Open Adjust tip to tune the selected brush. Reset loads its saved default into the editor. Cancel discards the session, including a reset. Done keeps the settings. Built-in tips use their factory settings. Imported tips retain their imported definition. Tips created or duplicated in the library have a “Use these settings as my default” option when adjusting them. A duplicate starts with its own independent default.

Libraries from earlier versions have no ownership or original-import record. Their last saved library definition becomes their reset point. Duplicate one of these tips to choose a new default. Exported tips and packs contain the current library definition and omit local ownership and reset history.

## Brush performance in the shared editor

In **Manage library**, choose **Test default tips** for factory settings,
**Test visible tips** for the current selection of tips or **Test tip performance**
for one tip. Studio can test an unsaved draft. The test takes a snapshot of the
settings at the start. Edits and drawing during the run leave that snapshot intact.

Tap **Run in background**, close the dialog or use Back to keep drawing.
Switching apps or locking the screen also requests background execution.
Android runs a foreground service with a CPU wake lock and a **Stop** action
when notifications are allowed. iOS 26 can grant continued processing.
When only limited background time is available, the test waits for the app
to return after that time runs out and retries any interrupted size.

Open **Manage library** or Studio and tap **Tip test** to check progress or
**View test report** after completion. **Stop** keeps all completed sizes
and discards the size in progress. One test runs at a time. The latest report
stays in memory until a new test starts or the app process ends. Use
**Copy report** to keep a copy. Nothing is uploaded.

[Stress v2.2](BRUSH_ENGINE.md#brush-stress-tests) uses a private 1024 × 768
sketch at 1× zoom. A worker measures CPU paint across a curve, a fast sweep
and, for pencil tips, a tilted side sweep. Each path gets 750 ms including
warmup and measures up to 48 frames. Drawing at the same time, changing apps,
device heat and power management can all affect timing. For comparisons,
leave the same release device idle with TipStroke visible.

The eraser chooser uses the drawing library, including pixel and custom tips. Select a tip to erase with its shape and texture. Eraser size and opacity are saved separately. The default is Round, or the matching pixel tip when drawing with a pixel tool. Existing Clean edge, Fine point and Soft fade selections migrate to Round, Ink and Airbrush respectively. Existing adjustments on the replacement take precedence.

**Library rule** · Each tip must be reproducible with Tip Studio controls. Extend Studio when introducing a new brush behavior. Put operations that act on document content in Tools. For example, **Tools → Stroke eraser** removes whole editable marks independently of the selected erasing tip.

In **Pinned**, hold and drag a tip onto another slot. For repeated moves, choose **Arrange pinned tips** and drag the tiles directly. Each drop saves the order and updates the canvas dock while the chooser stays open. The checkmark ends arranging. Pin replacement history follows each tip. **Arrange categories** still uses a separate list with confirmation and cancellation.

## Compare brushes on this device

Choose **Manage library → Compare brushes**. Use the current category, the
selected tip or all visible tips (up to 200 per run). Tap **Run** and keep
the window open. Cancel discards the run after the current worker returns.

**Share report** opens the share sheet with a searchable PDF of timings,
settings, light and dark samples and missing source images. If ChatGPT
is missing from the sheet, use **Save PDF**, then attach the file from
Files in the chat. Send numbered parts separately. Each PDF stays under
4,500,000 bytes. Saving a part selects the next unsaved part.

On Android, wait for the verified byte count after saving a comparison.
TipStroke syncs regular files, closes them and compares two separate
reads to the original, including the reported length where available.
The same check covers JSON tip packs and source checklists. The rendering
test also offers a [direct Downloads save](BRUSH_ENGINE.md#automated-device-comparison). If verification fails, keep the dialog open, retry
in Downloads or choose Share. A provider that delays reads or refuses them
can leave a file in the chosen folder. Check that copy before using it.
TipStroke never deletes a document from the chosen destination.

For an archive, choose ZIP under **File to export**. **Save ZIP** opens Files and advances to the next unsaved part on success.
**Share all ZIPs** opens one share sheet with every part. With one part
choose **Share ZIP**. To save or share one sheet or the report, choose it
under **File to export**. **Source images** in Manage library only exports
the missing-mask checklist as text.
The app never sends a comparison automatically.

The ZIP contains labeled JPEG previews, sheets of up to five rows, a readable
report with source requirements for imported tips, and measurements.json.
Large runs split into numbered files under 5 MiB each. Each part carries the
whole report and a subset of images. Choose an individual sheet or text
report from the file menu for a smaller upload. Review brush and device
names before sharing. No gallery artwork, original archive or raw mask is
included. Closing the comparison removes its temporary files.

The visual pass uses an independent blank Sketch for each gesture at 84 px
(16 for pixel brushes), zero tilt and red #FF3030. Read each row from left
to right on white and dark paper. Compare a full tap, straight lines at
25%, 60% and 100%, then a sinusoidal sweep from 25% to full and back.
These are normalized comparisons. Wide sprays can clip, a pigment mixer
may need existing paint, and JPEG is unsuitable for pixel equality tests.
Use the row number to find full UTF-8 names in the report.

For performance, repeat on the same hardware and build. Each worker warms
up once and measures up to 20 new 24-sample strokes within a soft 1.5 s
budget, completing at least one measured pass after warm-up. The simulated input frame times two engine calls plus stroke finish
on the last batch. Composite measures a separate viewport readback on CPU.
UI frames measure only the progress dialog. Process RSS includes other
work. Use the reported sample counts when interpreting median and nearest
rank p95. Device presentation latency and stylus lag need hardware testing.
