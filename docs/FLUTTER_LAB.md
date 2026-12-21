# Flutter migration build

The migration build opens the shared Flutter gallery on Android and iOS. On Android it uses the usual TipStroke package and signing key. In Core, open **TipStroke → Development → Other versions**, choose the newest **0.1.0-flutter** entry in **App versions**, and tap **Install**. A sketch from the single-canvas prototype appears as **Lab sketch**.

In Gallery, open **Settings → Export destination** for **Ask every time**, **Photos** (iOS) or **Gallery** (Android), and **Files**. Canvas actions also opens this setting. Ask every time is the default for images, GIFs and MP4s. In the development build, the motion export progress shows the destination and completed frame count. When exporting several drawings as images or movies, Photos and Gallery receive separate assets. Choosing Files saves a ZIP. Editable drawings and ZIPs go through the Files picker. If the photo library denies access, Save to Files keeps the encoded export available.

In the brush library, hold and drag a brush to reorder it. **Create tip** and **Duplicate and edit** open [Tip Studio](BRUSH_LIBRARY.md). Choose a **Stroke style** to change how the tip paints. Pencil has separate point size, grain and shading angles. For a stamp tip, use the image and drawing icons under **Stamp shape** and **Grain** to change its source. **Done** keeps your changes and **Cancel** restores your previous tip.

Pinch to resize thumbnails. Drawings, Trash and each stack remember their own size. **Empty Trash** asks for confirmation before permanently deleting the contents. Each drawing expires 30 days after it enters Trash. TipStroke checks on launch, on resume, when opening Trash and while the gallery is running. Existing items without a deletion date get 30 days from the first launch after upgrading.

To move an editable drawing between devices, export **Editable TipStroke project** and transfer the file as a document. On the other device choose **Import → TipStroke project**. If the sending app changes the extension or the system does not offer TipStroke, save the attachment to Files and use the same import command. The importer validates the package contents. Sharing records the destination app locally when the share sheet reports it, without asking for a recipient.

Gallery stacks show up to three overlapping sheets in gallery order, with the first drawing on top.

In Drawings, choose **Import → Recover older drawings** to bring projects from the earlier native editor into the Flutter gallery. This scan runs on request. Drawings keep their stack names and order. Existing editable copies keep their edits and their place in Drawings, Trash, or the vault. If a drawing cannot be read, the gallery shows the error and offers Retry. The original files stay on the device.

**Import → Photo** uses the photo's dimensions (fitted to the canvas limit where needed) and places editable paint above it. **Import → GIF or video** uses the media's oriented dimensions, opens on the first frame and keeps a local copy of the source. **Gallery options → Gestures and pen** uses the same preferences as the editor.

The **Share** button in the artwork, motion and gallery export dialogs opens the system share sheet for the chosen format. **Save** continues to use the export destination preference. Sharing several selected images or movies provides separate attachments. Sharing an editable selection preserves its project package.

The editor and gallery write editable packages directly to disk. Movie assets stream from their project files. Video import accepts source files larger than 512 MiB when device storage and its decoder support them. Native interchange has a 2 GiB uncompressed package limit. Editable gallery exports include the names and order of selected stacks. Importing a `.tipstroke` album reads one drawing at a time and recreates its stacks in the shared gallery.

Choose **+ New drawing** to browse the original stack of paper sizes. Scroll the size wheel or tap a preset to bring its sheet forward. A single scale shows the relative sizes of the sheets. Typing a custom width and height previews that paper too. Use **✓ Create** to confirm. The .29 picker estimates how many fully painted layers fit at the selected size. Its **From image** button uses the same importer as **Import → Photo**.

In the editor, **Export** sits beside **Back**, and **Undo** and **Redo** share a separate group across the screen. **Layers** shows the active layer and opens a floating panel for switching layers or importing a photo. Imported photos keep their source pixels and a writable paint layer above them. **Tools** holds the additional drawing tools, and **Eraser** stays in its own spot.

On mobile, turning the device keeps the gallery, paper and toolbar positions fixed. The controls turn in place and tool panels open beside the button that launched them. Close the color chooser with its X to keep the selected color. Use drawing gestures to move, zoom or rotate the paper.

**Animation timing** applies Loop, Once and Ping-pong to imported GIFs and videos as well as drawn frames. **Match source frame rate** fills in the drawing FPS from the selected clip. For GIFs with uneven delays, it uses the average rate. The drawing timeline uses whole FPS values from 1 to 60 and preserves the source timing.

A quick inward two-finger pinch fits the canvas. Slow pinches adjust zoom normally. In **Layers**, hold and drag through the names to reorder, or drop on a thumbnail to group. The insertion line or highlighted thumbnail shows what dropping will do. Layer thumbnails are reused when reopening the panel during the same drawing session. Dragging layer opacity previews on the canvas and records one undo step when released. The [parity checklist](FLUTTER_PARITY.md) tracks ongoing comparisons with the original editors.

When an original drawing contains a photo, the migration keeps a usable selected paint layer. If the photo was selected, the copy opens on a writable layer above it, creating one if needed. This lets you draw across the photo or on the paper around it. Previously saved Flutter copies with a photo selected choose the paint layer on the first pen or pencil contact. Select the photo in **Layers** to transform it or erase its mask. At the 64-layer limit the editor uses an available paint layer or explains how to free one.

You can try several positions when moving a selection. Lift and drag again to keep positioning it. Tap the canvas, tap **Select** again, choose a brush or use **Place selection** to finish. The entire move takes one undo step. **Cancel move** restores the drawing to the start of the move.

Open **Tools → Bucket fill** to fill an enclosed area. **Gaps** sets the largest break to close in canvas pixels (1 px initially, up to 4 px). Choose **Off** to let color flow through every opening. Dragging the color swatch onto the drawing uses the same setting. When filling empty paint up to an anti-aliased stroke, the fill color extends beneath the touching translucent edge. The fill undoes in one step. The small drop at the tap point grows into the reveal once the connected region is ready. The configured animation duration stays the same.

## Comparing input on a tablet

1. Choose Round and set stabilization to zero in Tip Studio. Draw quick corners, small circles and abrupt stops. Repeat with stabilization increased using the same size, zoom, and speed. The fixed-width tip controls for nib shape and pressure when comparing smoothing.
2. In the regular editor use Round on a normal paint layer with Elastic line off. The native preview can use Android input prediction. Compare the distance from the nib to visible ink in motion and whether the stroke ends where you stopped. Slow-motion video with the pen and screen in the same shot can measure physical delay.
3. Choose Pencil and hold its tip to open adjustments. Hold pressure steady, shade upright, lower the pen toward the glass, then rotate the barrel's leaning direction. Watch the reported angle and mark width. On Android the regular editor's Pencil has a shading transition around 45 degrees. More canvas actions → Diagnostics displays its raw tilt in radians.
4. Increase canvas size in the lab's **Canvas and layers** menu. Try more visible layers with marks on each one, a wide brush, repeated undo/redo, and a close/reopen. A large empty canvas uses very little tile memory. A large covered canvas, compositing multiple painted layers, and undoing a broad edit exercise different limits.

On iPad, choose a shortcut for **Double Tap** or **Squeeze** in **Settings → Apple Pencil**. While a drawing is open, the shared editor can switch to the eraser or the previous tool, open Colors, show the current tip adjustments, or open Drawing tools. Double tap requires a compatible Pencil. Squeeze requires Apple Pencil Pro and iPadOS 17.5 or later. Choosing Off leaves the editor alone, and iPadOS handles Run Shortcut.

## What moves with the drawing

The shared gallery and editor own brush sampling, sparse raster compositing, layers, selection, color, animation, replay and artwork export on both phones and tablets. Pressure, tilt and orientation come from OS pointer events. Native plugins provide file pickers, video playback, frame decoding and H.264 encoding. During playback, an ordinary video clip uses a muted native texture underneath the drawing layers. The canvas and clip panel share its decoder and use the exact compositor’s fitted placement, rotation and opacity. Scrubbing, exports, crossfades, GIFs, live recording and drawing layers that blend with the video still use the frame compositor. Unsupported player formats also fall back to frame decoding.

To animate an image, select its layer and open **Timeline options → Expand timeline → Frame actions → Record image motion**. Choose the last frame, then drag, pinch or twist on the drawing. The current frame's artwork, masks and layers stay visible as the image moves. **Apply motion** writes the poses across the range in one undoable edit. Applying to a shared image converts it to frame cels. **Cancel** restores the starting view.

The transfer path keeps the native source. Raster paint, original photos, supported image transforms and masks, layered animation and source media are editable in the copy. Original native undo history and process recordings belong to the original project. An exported editable package can be opened in either native host subject to its own feature support. For example, the older Android editor only applies a shared photo erase mask, while the shared editor supports a different mask for each animation frame. See [project format](PROJECT_FORMAT.md).

Dart now handles the brush math on both platforms. Legacy Jetpack Ink preview prediction and the old Apple brush renderer can produce different marks from newly painted Flutter strokes. Imported raster ink retains its original pixels.

### Build the embedded iOS editor

On macOS with Flutter 3.50.1, CocoaPods, JDK 17 and Xcode installed, run `./tipstroke ios` to build the embedded editor and `./tipstroke ios-test` to exercise it on the iPhone and iPad simulators. To run from Xcode, prepare the host with `tools/prepare-ios-flutter-host.sh`, then open `ios/Runner.xcworkspace` and select the **Runner** scheme. The workspace links the engine, app assets and plugin registrant into the existing app bundle.

The **Embedded Flutter editor on iPhone** workflow exercises the same native gallery entry on the simulator, creates a drawing, checks the ink after terminating and reopening the app, and examines the saved tile data. Its result bundle includes before-and-after screenshots.

## Measuring this migration

Run `flutter test` from the repository root for the shared regression suite and `flutter test tool/incremental_save_benchmark_test.dart -r expanded` for the autosave workload. On an 8192² sparse canvas with 368 allocated tiles, 12 successive single-tile edits in one Linux run took 7.3 ms median and 14.5 ms maximum to save incrementally. The former full-image snapshot path took 99.7 ms median in the same run. This measures save time on a cloud CPU.

At fit zoom, each screen pixel can cover many original ink pixels. The shared editor averages premultiplied color and alpha in each occupied tile before uploading its reduced texture. Zooming back in reads the original tile again. Gallery thumbnails and full-screen previews average the saved artwork over each output pixel. These views can show fine strokes between sample centers without allocating an 8192² display bitmap.

When opening a saved gallery preview, the reader inflates the visible frame and shared paint. The preview uses the already rendered photo tiles. When opening the editable drawing, the store still loads the document's other cels, source photos and masks.

The mobile workflow replays recorded pressure, tilt and direction samples through every stock tip and each pen nib. It tests pencil, smudge, eraser, compositing and undo/redo, saves and reopens the picture on each OS, then compares the full 256² ARGB buffers byte for byte. It also checks native H.264 encode/decode with known video frames. The signed Android upgrade and embedded iPhone gallery checks exercise actual app entry points and persistence.

## Large brushes in the eighth trial

The shared renderer fills the fully covered rows of a hard round dab directly in sparse tiles. It still computes the anti-aliased rim and retains each touched tile’s pre-stroke pixels for cancellation, undo and partial opacity. Textured brushes write contiguous parts of a tile together. Smudge copies its source pixels before it writes overlapping strokes.

The cloud Flutter test applied 20 pointer updates over 120 document pixels. Each result is the median of five warm runs, including starting and committing the stroke. The following times are for a 256 px brush on the same 4096 × 4096 canvas.

| Tool | .7, ms per stroke | .8, ms per stroke |
| --- | ---: | ---: |
| Direct round | 118 | 4.7 |
| Pencil | 178 | 81 |
| Eraser | 179 | 4.5 |
| Smudge | 208 | 70 |

Run `flutter test tool/large_brush_benchmark_test.dart -r expanded` from the repository root to repeat the workload at 64, 256 and 512 px. These CPU-side debug timings exclude display refresh and stylus delivery. Pencil and Smudge still process individual pixels across the brush footprint.

## Signed Android comparison for 0.1.0-flutter.5

These runs used the universal APK from Core on API 35. Each editor received the same 32 measured stylus swipes after four warm-up strokes. Memory is total process PSS after the workload. CPU time includes rendering and autosave.

| Canvas | Painted layers | Native / Flutter memory | Native / Flutter CPU | Native / Flutter undo steps accepted out of 32 |
| --- | ---: | ---: | ---: | --- |
| 1024 × 1024 | 4 | 89.2 / 142.8 MiB | 3.38 / 3.25 s | 32 / 32 |
| 2048 × 2048 | 1 | 123.3 / 143.7 MiB | 1.92 / 3.74 s | 32 / 32 |
| 4096 × 4096 | 1 | 146.9 / 152.3 MiB | 2.19 / 4.63 s | 32 / 24 |
| 8192 × 8192 | 1 | 137.7 / 176.2 MiB | 1.86 / 4.83 s | Flutter undo could not be measured visually |

Both editors displayed the strokes again after redo through 4096². At 8192² the Flutter drawing looked blank at fit-to-screen zoom on this emulator, including after a cold reopen. All 36 strokes were present in storage, with 948,480 painted pixels across 532 tiles. This is a display defect in the published `.5` build. [Signed APK and upgrade check](https://github.com/khonager/TipStroke/releases/tag/flutter-lab-5) · [Matched emulator measurements](https://github.com/khonager/TipStroke/actions/runs/46615287571)

## Capacity measurements for 0.1.0-flutter.3

The Flutter engine trial replays real brush operations, rewinds and reapplies every retained edit, and compares the serialized document byte for byte after redoing and reopening it. Run `flutter test tool/capacity_benchmark_test.dart -r expanded` inside the repository root. The measurements below come from one Linux Flutter test process.

| Workload | Allocated layer tiles | Raw tile pixels | Save and reopen |
| --- | ---: | ---: | --- |
| 8192 × 8192, 64 sparsely painted layers | 452 | 28.25 MiB | 297 ms save, 216 ms reopen |
| 2048 × 2048, 8 densely painted layers | 2048 | 128 MiB | 698 ms save, 729 ms reopen |
| 4096 × 4096, 400 single-tile taps | 1 | 64 KiB | 256 edits retained and replayed |
| 4096 × 4096, 40 full-width lines, 24 px wide | 32 | 2 MiB | 8 edits retained and replayed |

Layer tiles contain 128 × 128 pixels in the lab. The measurements above used a 16 MiB undo budget. The mobile editor now sizes undo history from the host memory allowance and canvas dimensions, between 8 and 96 MiB, with up to 256 edits. If the host cannot report an allowance, the editor uses 16 MiB. A memory warning preserves existing undo and redo. The next edit trims older undo entries to at most 16 MiB. The newest edit is always retained, even if it exceeds the budget. Diagnostics shows the current budget. Other memory includes display images, composites, history, and save buffers. The native editor uses 256 × 256 tiles, a history limit of 256 edits per selected layer, and a memory-sensitive history budget. With a 256 MiB Android heap allowance, native layer admission is 46 at 1024², 10 at 2048², and 1 at 4096² and 8192². These limits apply when adding layers. The lab allows up to 64 layers and allocates tiles as they are painted.

A previous native-only Xiaomi Pad 6 trace used a 5632 × 5632 canvas at 60 Hz and a 180-document-pixel brush. In two synthetic crossings, the 95th-percentile time from the app receiving input to its wet-ink draw was 13.99 ms for Jetpack Round and 66.83 ms for Ink. Those software timestamps exclude the digitizer and display scanout. [Device trace](performance/tablet-after.txt)

### Matched Android emulator trials

Each row used one API 35 x86-64 emulator with a 256 MiB app heap. The trial installed the published APK and ran both editors on that emulator with identical screen coordinates and timing. It used native Ink and Flutter Direct round, recorded Android process PSS after 32 swipe commands, tapped undo 32 times, then redo 32 times. The runner checked saved canvas dimensions and found painted tiles in every requested layer. The drawing region matched the painted screenshot again after redo in every case.

| Square canvas | Painted layers | Native process PSS | Flutter process PSS | Drawing region after undo compared with the starting screenshot |
| --- | ---: | ---: | ---: | --- |
| 1024 | 4 | 102.6 MiB | 117.8 MiB | Both matched |
| 2048 | 1 | 121.6 MiB | 126.5 MiB | Both matched |
| 4096 | 1 | 138.2 MiB | 148.2 MiB | Flutter matched; native retained ink |
| 8192 | 1 | 117.4 MiB | 198.4 MiB | Both retained ink |

These are individual post-workload memory samples. Total memory includes the editor and platform runtime. At 8192² a subset of the injected strokes produced distinct visible bands, so the screenshot counts cannot establish the exact number of undo entries. This emulator did not expose an equivalent per-editor presentation track for Flutter. Physical pen response still needs a hardware comparison. [Action run with screenshots, persisted-document checks and traces](https://github.com/khonager/TipStroke/actions/runs/46438570712)

A second matched run measured CPU consumed by all app threads over the 32 identical 95 ms stylus swipes and a one-second settling period, including rendering and autosave. Native Ink / Flutter Direct round used 3.57 / 2.87 CPU seconds at 1024² with four painted layers, 2.23 / 3.22 at 2048², 2.17 / 4.17 at 4096², and 2.32 / 5.42 at 8192², each of the latter with one painted layer. The second run reproduced the undo/redo outcomes. These are workload totals; neither elapsed pen latency nor a framework-wide speed ranking follows from them. [CPU trial and artifacts](https://github.com/khonager/TipStroke/actions/runs/46439068258)

### Selecting several layers

In **Canvas and layers**, tap a layer name to make it the sole active layer. Tap another layer’s thumbnail or hold its row to add it to the selection. Painting still targets the active layer. **Duplicate selected layers** copies the selected layers in order, preserving links between their copies.

With **Select**, drag a selected region to move paint on all selected paint layers together. A selected image layer moves as a whole and keeps its original image, mask and transform. Lift to adjust the position, then tap **Place selection** to apply the entire move as one undo step. Cancel restores every participating layer. Copy, cut, erase and the transform editor also operate on multiple selected paint layers.

### Undo endings

Tap Undo for one immediate step. On a paint page, holding Undo visually retracts recent eligible strokes from the pen lift back toward the start. Reduce Motion and unsupported edits use instant steps. Hold it to start undoing after the long-press delay, then repeat about every 180 ms. Release to stop. A slow frame never queues extra steps. This also applies to the shared vector header and Undo clip edit. Hold Redo on a paint page to browse alternate endings.

On a paint page, undo a few edits and draw again. A dot on Redo means alternate endings are available. Hold Redo to choose one. Tapping Redo follows the current path or opens the chooser if there are no forward steps. Switching goes to the selected ending. Undo from there to reach any earlier step that is still in memory. Only the chosen state is saved as the current artwork. Closing the document or losing the page from the in-memory page cache drops the alternatives.

The paths share unchanged edits and use the same tile swaps as Undo and Redo. At most six alternatives share the 256-edit limit and adaptive tile budget with the active path. The oldest alternative goes first. A memory warning releases all alternatives. Simple still drawings get a sample of at most 48 × 48 pixels when leaving an ending. Complex drawings with clipping, photos, video, multiple frames or more than 12 layers use a history icon. New drawing samples never generate thumbnails.

### Tools and Transform

Hold a brush or Eraser to show its sliders. The bottom dock has one row. The side dock has one column with Size above Opacity or Strength. Switching tips, including through the library, keeps the controls open and loads the selected tip’s values. Tools without sliders hide the controls until you return. Hold the active tip again or tap the empty desk outside the paper to close them.

Selecting a tip briefly shows its name. During adjustments the center stamp shows the current size and opacity. The imprint has no aiming marks.

Tap a slider’s round thumb to save its current value. The small ticks are saved stops. Slide close to snap, then tap the thumb again to remove that stop. Drag farther away from the track for fine control without snapping. Each tip has up to eight stops per slider. Adding a ninth replaces the oldest. Erasers have separate stops and screen sizes are separate from canvas pixels. Stops are stored in local brush preferences.

Tap the Tools slot to open the tray. Its icon remembers the last tool. Hold it to repeat that tool or to show the inline controls for Smudge, Color push or Lasso fill. Smudge and Color push remember separate sizes and strengths. Find **Adjust tip** between the Size and Opacity sliders.

The Smudge and Color push size previews sample the paint under the center of the viewport. They simulate one short rightward movement at full pressure using the live tool settings. On blank or uniform paint you may see only the outline. The eraser shows the underlying layers. At partial opacity, repeated dabs during one continuous eraser stroke are limited by the strongest coverage at each pixel. Lift and start a new stroke to erase more. Pixel erasers ignore the current drawing color.

Choose **Transform** from Tools for the selected paint layers or from Select for a region. Drag to move, use the corners to resize, drag the round handle to rotate or use two fingers to scale and turn. The dropdown switches between uniform, freeform, distort, warp and local adjustments. The checkmark or switching tools commits one edit. Cancel discards it.

Direct dragging inside a selection and Transform share the same cached preview and final pixel transform. Select keeps its outline and lets you pick up the floating selection again. A pinch after starting a move changes the selection. Starting with two fingers navigates the canvas. A simple move follows fractional coordinates and snaps to whole pixels on placement. Selected photo layers move in their entirety, including areas outside the selection, and are rendered from their original files at placement.

The preview uses a separate repaint boundary aligned to the editor camera, with two textures capped at 768 pixels on the longest edge. The moving pixels are composited above the stationary artwork during the gesture. Applying samples the original tiles at document resolution and preserves layer order.

Run `flutter test tool/selection_drag_benchmark_test.dart -r expanded` from the repository root to time steady movement of a 512 × 512 selection. The benchmark measures pointer handling and the Flutter test frame after warmup. It excludes initial capture, final placement and physical display timing.

## Vector drawings

In the gallery choose **New drawing → Page layout → Vector · SVG**. Choose an aspect ratio. A square works well for an app icon. Draw freehand, lines, ellipses or rounded rectangles. Use the arrow to select a path, drag its body to move it or drag a handle to edit a point. Use the hand to pan or two fingers to zoom and rotate. The white paper is transparent on export.

Open **Vector files** for SVG import and export, or choose the long edge of a transparent PNG from 64 to 4096 pixels. Export from the canvas for full resolution. Gallery image previews use a 512-pixel cover of the first frame. The project keeps editable SVG strings in the optional `vectorFrames` manifest entry. Keep the project for further edits and use a build with vector support. Older builds only understand the cover.

**Insert stick figure** adds a compound path. Duplicate a pose, move a hand or joint and use **Add 5 in-between frames** on the second pose. Corresponding points move in straight lines, so use matching paths in the same order. Check motion with Play. Animated SVG export loops at 12 fps in viewers with SVG animation support. The editor supports up to 240 frames.

SVG import fits static paths and basic shapes into the current frame. Use solid hex colors and flatten transforms and effects first. Stroke caps and joins become round. Text, embedded images, CSS, gradients, scripts and animated SVG import are unsupported. DrawingPage shares the paper, camera, pointer handling, toolbar and keyboard shortcuts across formats. SVG projects supply their own path painter, tools, history and pose controls. A project currently uses one format throughout.
