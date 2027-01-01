# Input

## Gallery input

On desktop, hold Ctrl and scroll upward over the gallery to enlarge thumbnails. Downward scrolling makes them smaller. The gallery reuses pinch sizing and its per-stack view preferences. Plain wheel scrolling remains available. The anchor is vertical and a change of column count can move a card horizontally.

A primary mouse click outside the active tip panel dismisses that panel before the size and opacity rail. In the drawing dock, hover shows the group shortcut name. Hovering an individual brush shows its brush name. Aa controls the visible names in the dock, compact picker and full library together.

## Editor orientation

The default orientation policy is the system policy. Opening a drawing leaves the native rotation channel idle. The Flutter gesture preference `rotateInApp` defaults to false. Turning on **Rotate in TipStroke** subscribes to physical turns on drawing routes. That subscription holds the native window steady and rotates only the controls. The temporary screen lock also holds the window and freezes the current control angle. Unlocking returns to the latest physical angle if enabled or releases the subscription to the system. Closing the editor releases it in either case. `rotationLocked` independently controls two-finger artwork rotation.

## Text and Font Studio

Open **Tools → Text** and type in the field. Tap the canvas to position the text, drag the lettering to move it, or drag the large lower-right handle to resize it. Drag the circular arrow above the box to rotate the text around its centre. **Layout → Rotation** adjusts the angle and **Reset rotation** returns it to zero.

Drag empty space to pan. A two-finger pinch navigates the canvas, even when the first contact is moving the type. The text stays at its current document position as you zoom. Lift both fingers and drag the text again to resume placement. The panel sits beside the artwork on wide screens and below it on phones. **Font** previews your first line in each face and offers search, favorites and imported fonts. **Style** controls bold and italic. **Layout** adjusts tracking, line height and centering. Size, alignment and the color picker are available on every tab.

**Import font → Browse Files…** accepts TTF and OTF files up to 20 MiB each. Select a file to preview it on the canvas. Switch **Preview on canvas** off to compare it with the original. Only **Import & use** writes the selected font to the local library. A canceled preview can remain registered in the current Flutter process until restart.

**Font Studio → Create font** opens the character grid. Tap a character to draw with the usual brushes. Use the coral baseline and faint guide to keep the size consistent. Press Back to save and return to the grid. Tap a drawn character to revise its original sketch. **Add characters** accepts individual Unicode code points beyond the built-in Latin letters, digits, accents and punctuation. Space is automatic. **Preview** starts with characters you drew and accepts your own sample. **Save & use font** adds a snapshot to the local font library. **Export TTF** writes a standalone font.

Each draft keeps editable 240 × 240 sketches and alpha masks. Background paper and guides are excluded. Export follows the outlines of pixels with at least 64/255 opacity, including holes, with automatic side bearings. It supports up to 2,048 drawn characters in one monochrome face. Undrawn characters use available fallback fonts in the editor. The exported font includes only the drawn glyphs and space. There are no custom kerning pairs, ligatures or contextual shaping rules.

**Done** commits the text as a layer. In **Layers**, open its options and choose **Edit text** to revise it or **Convert to paint** to work on its pixels. Editable text is shared across animation frames. Convert it before separating frames. Local saves and editable project packages retain the lettering settings, font identifier and rendered tiles. They do not embed personal font files or drafts. To edit with the same custom face on another device, import that exact font file.

## Fine adjustments

Start dragging a slider along its track, then pull your finger or pen away from the track without lifting. Slide parallel to the track to make smaller changes. Move closer to speed up again. Lift to keep the value. On a vertical slider, pull sideways. In a scrolling panel, start along the track so the panel stays still.

This works with both handles of a range slider and while trimming or moving a video clip on its strip. At 120 logical pixels beyond the control, standard sliders move at one tenth of their usual speed. Stepped controls accumulate small movements until they reach the next step. Tip size and opacity keep their existing fine increments.

## Routing

Drag with a pen, pencil, primary mouse button or a finger configured to Draw from the desk into the paper. Leave and re-enter as often as needed. A temporary guide follows the stroke outside the paper. It follows the changing brush footprint, including pressure, speed taper and tilt. Round airbrushes and soft ink preview their feathering, pressure and flow. Airbrushes keep the strongest overlapping dab while soft ink builds up. Other outlines can lighten very dark ink for visibility. Surface textures and lighting remain approximate. On lift, the editor finishes queued and stabilized samples, commits the painted parts together and clears the entire guide, including the last dab. A tap outside still dismisses controls. Selection, erasing, fill, navigation and color sampling keep their previous routing.

When ordinary freehand painting runs behind, a fine coral trail connects the last painted point to pending pen input. It clears as the paint catches up. The trail is display-only and can update between paint operations. A single slow operation can still hold up a frame.

- `TOOL_TYPE_STYLUS` draws and captures pressure, tilt, orientation, timestamps, button state, pointer ID, and cancellation.
- `TOOL_TYPE_ERASER` uses the same tip engine with clear blending.
- Stylus hover shows the current tip footprint in document pixels, including Pencil tilt and barrel orientation when the device reports them. **Tip preview while hovering** in Settings can disable it.
- The primary and secondary stylus buttons are edge-triggered and configurable. Defaults are **Switch tip / eraser** for the primary button (normally nearest the tip) and **Undo** for the secondary button. Mappings are stored locally and can also be set to redo or disabled.
- Button input accepts Android's standard stylus `MotionEvent` bits, legacy primary/secondary/tertiary mappings from stylus-class devices, and Android 14's dedicated stylus `KeyEvent` codes. Xiaomi Pad 6 compatibility additionally recognizes the Smart Pen 2's observed `KEYCODE_PAGE_UP`/`KEYCODE_PAGE_DOWN` events while the editor is active. Duplicate motion/key delivery within one physical press is suppressed.
- In the shared editor, Android Page Up/Page Down count as pen buttons when the event or input device identifies a pen. Named pen devices also qualify across manufacturers. Xiaomi, Redmi and POCO tablets accept built-in non-alphabetic page keys even when the pen has a separate device ID and has yet to hover. The editor also accepts recent pen contact from the same non-alphabetic device. Ordinary keyboard Page Up/Page Down stays available by default. For pens that send other keyboard shortcuts, use **Gestures and pen → Assign tablet button** and press the key. A binding also applies to the same keyboard shortcut while drawing. Stationary pen button presses and dedicated keys forwarded by the device use the same local mappings as contact and hover. Stock Android 15 reserves dedicated stylus key codes for system shortcuts before applications can receive them. Existing Android pen mappings carry over unless the shared gesture settings already specify that button.
- Turning a stylus over temporarily uses the eraser for ordinary pen, pencil and pixel brushes. Lifting or canceling restores the selected brush and size. Apple Pencil double-tap and completed Pencil Pro squeeze use the iPadOS gesture choice for eraser, previous tool, colors, drawing tools or ink attributes while the canvas is active. To override those actions, turn off **Use iPadOS Pencil actions** in **Gestures and pen** and choose the double-tap and squeeze actions separately. Enable the gesture in iPadOS first. Disabled and system-reserved gestures stay with iPadOS.
- Finger behavior comes from local `GestureSettings`. Defaults are one-finger drag to navigate, one-finger hold to pick color, two-finger tap to undo, and three-finger tap to redo. One-finger drag can instead be set to **Draw**, which treats a finger or passive capacitive pen as a full-pressure drawing pointer. Android reports both as touch, so they intentionally share this mode. Adding a second finger cancels the provisional touch mark and immediately hands the gesture to two-finger navigation.
- Scroll the gesture's action list in Settings to reach every choice, including **Disabled** below **Redo** for one-finger drag.
- One-finger drag can instead smudge the selected paint layer. Smudge exchanges premultiplied color and alpha between pickup and destination: fully painted areas blend without losing coverage, while transparent edges transport existing pigment instead of creating more. It snapshots only affected tiles and groups the whole finger gesture into one undo transaction.
- While transforming an image, use the pen or one finger to edit it. Start with both fingers inside the image frame to resize, move or turn the image. Start with either finger outside to pan, zoom or rotate the canvas. Crossing the frame during a pinch keeps the original target. When one finger lifts the other stays idle until release. The next contact edits the image again. Motion recording retains its separate image gestures.
- Resize canvas mode places native drag handles at all four corners and edge midpoints. Dragging a handle changes the corresponding document edges in whole pixels, with each side clamped to 16–8192 px. The preview shows added paper and shades cropped pixels; Cancel leaves the document untouched, and Apply commits the previewed bounds.
- Two or more fingers continue to pan, zoom, and rotate the camera simultaneously; rotation can be locked. Scaling and rotation are anchored at the gesture centroid, so the document point between the fingers remains beneath that point while pinching. After a moved multi-finger gesture loses a pointer, navigation rebases to the remaining finger so a configured one-finger drag can continue without a jump.
- In the shared editor, quickly pinch inward with two fingers and release to fit the canvas to its saved orientation. When rotation ends, the nearest 90° turn becomes that page’s default. A slight tilt stays in the current view until Fit or reopen. Rotate back to change the default again. The ordinary pinch still zooms continuously while both fingers are down. A slow pinch, a substantial rebound, a third finger, or a canceled gesture leaves the manual camera position in place.
- Use **Select** to outline an area. Drag inside it to move pixels, or tap **Modify** to change the boundary. Choosing a tip keeps the selection active for painting and erasing. On an image layer the selection constrains erasing, while moving the image moves it as a whole.
- Tap **Add layer** for paint. Hold it, right-click it or open its **Layer types** arrow for a blank SVG layer, a photo, or an SVG file. **Import image** also opens the photo picker directly. Keyboard users can focus the arrow and press Enter.
- The three dots on a layer open actions beside the row where space permits. On narrow screens the list uses the free area between toolbars. Scroll for more actions. The close button stays visible. Back or Escape returns to Layers.
- Selecting a layer keeps the layer list compact. Its chevron expands settings below the row, with icon actions and inline opacity/image-scale sliders. Tap the chevron again or select another layer to collapse. Back/Front buttons are removed; long-press drag reorders layers.
- In the Layers panel, hold a layer row to drag it. Rows stay in place until release. Over the name/control side, a blue line marks the nearest legal gap and a label says which layer or group it is above/below. Drop on a thumbnail to group two layers. To join an existing group, drop on its heading, a member thumbnail or the middle of a member row. A blue outline marks the target. The panel scrolls when a dragged layer nears its top or bottom edge, gradually speeding up toward the edge. A right swipe still adds a layer to the multi-layer selection.
- In the shared editor, erasing with multiple layers selected previews the erase on all eligible layers. Lifting commits the paint and editable photo masks in one undo step. Cancel restores the original tiles. Hidden, locked and transparency-locked layers are skipped. Image masks retain their original source pixels.
- **Canvas actions → Canvas preview** shows the full drawing independently of the canvas zoom. Drag the window to move it. Pinch with both fingers on the preview or pull any corner to resize it. Push past either side to tuck it. Tap the drop to restore the previous size or pull inward to choose a new size. To remove the preview, release it over the trash target or choose **Hide canvas preview**.
- **Canvas actions → Hide controls** keeps the drawing active and expands the workspace. Tap **Show drawing controls** or press Android Back to restore the controls.
- Expand a drawing animation and tap **Show hold lengths** to widen thumbnails by their exposure. Width stops growing at five ticks and the badge shows the actual hold. Tap **Equal frame widths** to return. The coral line marks the current tick.
- **Loop a frame range** replaces the scrubber with two gold handles. Move them to choose the first and last drawing, then play. Each endpoint includes its entire hold. **Clear preview loop** or collapse the timeline to restore ordinary playback. This rehearsal loop never trims the project or the exported animation.
- Tap the FPS and hold readout to enter any whole rate from 1 to 60 or choose 12, 15, 24, 25, 30 or 60 fps. In **Motion guides → Frames**, tap the current drawing rate to type a value or pick a preset up to the project rate. Press **Apply** to confirm.
- In **Export animation**, check the scaled preview, pixel dimensions and duration before saving or sharing. GIF previews use palette reduction. **Loop GIF** affects the file independently of project playback. MP4 is silent and pads odd dimensions to even sizes. PNG ZIP includes one file per tick and timing metadata. The preview fits within 480 pixels on its longest edge and can skip late frames on slow devices.
- For a drawn animation, open **Export → Sprite sheet**. Set columns, the gap between cells and cell dimensions in pixels. Larger cells add transparent space. The preview shows the exact layout with guide lines that are omitted from the PNG. Turn on **Include timing JSON** to keep frame holds, repeats and playback mode in a ZIP with the PNG.
- In the gallery, open **Import → Sprite sheet**. Select a PNG and confirm cell width, height, gap, frame count and FPS, or select the exported ZIP to restore these automatically. The result is a new animation with one editable paint layer. Use **Export editable project** to keep separate layers.

- If a save fails, keep the drawing open. **Retry** writes the current edits to the same project. **Save a copy** exports an editable file through Files and keeps the original pending. For a book it exports the current page alone. Check the exported copy before closing. Editable files can include original photos, hidden layers and replay data. For viewing only, inspect a flattened PNG before sharing.
- To reorder a frame in the shared timeline, hold its chip, drag to another frame, and release at the shown insertion line. The selected frame stays selected after it moves. Source-timed video cels keep their original time order.
- **Tools → Layer picker** lets you press and drag with your finger, pen or mouse. The loupe shows a 9 × 9 grid of document pixels in the same orientation as the paper. Release to select the topmost visible artwork in the outlined center cell and return to your previous tool. A locked hit shows its name. Locked hits and blank paper leave the selection unchanged. Pinch to navigate without picking. **Gestures and pen → Pick layer** gives a finger hold the same loupe. A pen button can pick directly.
- **Tools → Hand** pans with a finger, pen or mouse. **Tools → Laser pointer** shows a red dot on contact and a trail that fades over 750 ms. The overlay never enters a layer, undo history, recording or export. Both tools temporarily override one-finger drawing and hold shortcuts. Select a brush to resume the configured gestures.
- **Canvas actions → Gestures and pen** sets finger behavior. Hold to sample a color with the default mapping. **Canvas actions → Icon legend** and **Gallery options → Icon legend** list controls by number and meaning. See [Icon designs](ICON_DESIGNS.md) for exporting drafts, trying contenders and viewing final choices.
- Tap an entry and choose **Draw icon** to open its own 240 × 240 px sketch with a 20 px Stabilized round tip. Leave about 20 px clear on each side. Go back to save the draft and preview the marks at 64, 24 and 19 px. The button supplies the color. Paper is excluded.
- **Apply icon** changes every use of that symbol on this device. **Edit draft** resumes the sketch. **Restore original** removes the applied replacement and keeps the editable draft. Closing the preview leaves the current icon unchanged.
- The wider editor shows the current zoom by Undo and Redo. **Canvas actions → Diagnostics** displays canvas paint and input rates, reported pressure and tilt, paint tiles, undo, and resident process memory.
- A completed lasso owns a copy of its sampled points, so clearing the temporary gesture buffer cannot invalidate later hit testing or movement. Moving a large selection visits only tiles that contain selected pixels and their destination tiles.
- In the expanded drawing timeline, short sequences fill the strip. Longer ones scroll once the previews reach their normal width. Pinch inward all the way to keep every frame visible as you add or remove drawings. Very dense sequences use narrow frame marks. Spread your fingers even slightly to lock the new scale. Pinch back to the limit to resume automatic fitting.
- Choose **Timeline options → Select frames** or tap the checklist in the expanded timeline. Tap individual drawings to toggle them. To select a range, tap one end and hold the other. The select-all button lets you mark everything and then uncheck drawings to keep. Keep at least one drawing. Tap the trash can to delete the selection together. Undo restores the entire cut, including holds, artwork and selection of the active frame. Video drawings retain their timestamps.
- Open **Motion guides** from Timeline options or the red record button. On a video, set the start time, choose 1×, 0.5× or 0.25× speed, tap **Record** and trace a subject or tap positions. Stop to review the path. Recording adds no paint or frames. A take stops at the end of the video, two minutes of project time or 20,000 samples.
- **Trim** starts with idle time removed. Drag the handles back out to recover it. The first mark stays aligned with video. On a regular animation it starts at the recording playhead. **Position** moves the take in time. **Style** changes the point, trail or accumulating ink and opacity. Use **Guide actions → Smooth path** to soften jitter, or **Record again from start** to replace a take. An empty retake leaves the old one intact. The red record button adds another pass.
- **Frames** shows a dot for each drawing position. Step through with the arrows or play the preview and change the drawing rate. Two seconds at 6 fps gives 12 positions in a blank animation. The count includes existing drawings within the take. **Generate** splits holds as needed and returns to the timeline for drawing over the guides. Use the eye button to check the artwork with guides hidden. The guides stay out of exports. Undo generation before trying a sparser rate to avoid keeping the previous drawing positions.
- For a drawing animation, select painted pixels on one unlocked drawing layer and open **Frame actions → Motion guides → Move selection → Record**. Drag anywhere to move the selection. Lift to switch to **Stretch** (drag up to lengthen, sideways to widen) or **Rotate** (circle the center). Stretch holds the bottom edge at its midpoint. Pauses between drags stay in the take. [Phone recording view](motion-stretch.png)
- **Stop** opens [review on the canvas](motion-review.png). Play, pause, scrub or step. Tap **Smooth** to preview at individual output frames. Drag the sliders or tap the numbers for 2–240 frames and 1–60 project FPS. Output duration equals frames divided by FPS. The initial count follows source time up to 24 frames. Both endpoint poses are included. Recording stops at two minutes or 20,000 samples.
- **Apply** places one pose per tick from the selected drawing on an editable layer. Existing cels keep their timing, holds split as needed and the final drawing continues if the take extends the timeline. Only the affected portion of the source hold loses its selected pixels. Changing project FPS affects playback of the entire project. One undo restores timing, selection and paint. **Retake** starts over and **×** discards the temporary recording. Neither creates a guide or frames.
- **Frame actions → Record stroke reveal** uses the same review controls for a single pen or pencil stroke on an ordinary unlocked drawing layer. Apply adds a separate reveal layer. Video, reference layers, alpha lock and Paint inside retain range-based recording. Existing saved guides and video-synchronized selection paths retain their translation and timing tools. Photo motion and drawing history replay stay separate.
- **Frame actions → Record permanent ink at project FPS** keeps the original cumulative recording behavior for paint projects. Image motion uses the existing drag, pinch and twist controls and requires at least two frames.
- Canvas navigation supports up to 256× view scale so 16 px pixel-art canvases can fit the screen and still zoom further without a jump when pinching or using a wheel.
- Pixel pencil, Pixel line, and Dither appear in the drawing tip list at every zoom. Their previews show the integer-cell stroke. Open the chevron in a tip group to search all drawing tips. Small canvases open with the 1 px Pixel pencil. Pixel tips support sizes from 1 to 32 px. Pixel line connects the first contact to the current contact, and Dither paints an anchored checkerboard. Eraser uses the same integer grid when a pixel tip is active.
- Primary mouse drag paints through the same native stroke pipeline at full pressure. Secondary or middle drag pans the canvas. Wheel or two-finger trackpad scroll pans; holding Ctrl/Meta zooms around the pointer, and Shift converts a vertical wheel to horizontal pan.
- The Android Emulator presents an ordinary host click as a touchscreen contact. On emulator builds, a single such contact is treated as a full-pressure mouse stroke; adding a second simulated contact cancels the provisional stroke and switches to normal multi-touch navigation.
- Pen tablets use full pressure, tilt, orientation, eraser, and side-button data whenever Android reports `TOOL_TYPE_STYLUS`/`TOOL_TYPE_ERASER`. A host or emulator that reduces the tablet to mouse events can still draw, but only at full pressure.

## Linux input

The native Linux runner uses Flutter pressure, hover, eraser and barrel-button events. It reads GTK tilt axes for the corresponding pen timestamp. In **Gestures and pen**, **Assign tablet button** learns a GTK pad button or a keyboard shortcut emitted by the tablet driver. Bindings are local to the editor.

The Pantheon launcher runs the Android APK in an emulator. A resizable scrcpy window forwards pointer events to the Android drawing surface. When the input path supplies a mouse event, drawing uses mouse pressure. Check pressure, tilt and eraser behavior on the intended pad and host configuration. [Linux setup](LINUX.md)

## Original Android stylus handling

[Stamp scheduling](BRUSH_ENGINE.md#cooperative-stamp-scheduling) can show a thin temporary trail during expensive pen strokes. Final ink continues after lift. Starting another edit finishes any released ink first.

Stylus has priority. Once a stylus stroke is active, touch cannot navigate or corrupt it. `ACTION_CANCEL` cancels the active wet renderer and drops pending samples. `requestUnbufferedDispatch` and Jetpack motion prediction are used for lower latency.

The camera matrix transforms screen events to document coordinates once at input. Navigation changes the view matrix only and never resamples document pixels.

Color picking opens a native magnifying loupe after the configured hold delay. The loupe follows the finger, shows enlarged composite pixels, outlines the pending color, and suppresses navigation while active. The active tip color changes only when the finger lifts; cancellation or adding another finger dismisses the loupe without changing color. A stylus always retains priority and always draws regardless of finger mappings.

## Tip controls

Hold the current tip to open the rail. **Adjust tip** sits between Size and Opacity. Size changes affect the next samples of a wet stroke. Android volume keys also step through sizes while the rail is open and the pen is hovering or drawing. The non-alphabetic Xiaomi Smart Pen Keyboard sends Page Up and Page Down for its two buttons.

Size sits above opacity on a narrow edge rail. Hover or hold either track to see its name, number and units. Drag vertically for a coarse change. Slide sideways while holding to slow the adjustment progressively. At 120 logical pixels beyond the track, six logical pixels of vertical travel change size by one unit or opacity by one percentage point. A tap jumps to the tapped position. The canvas center briefly shows a stamp of the adjusted tip.

Tip Studio keeps a compact live tip preview pinned above its scrolling controls for Pencil, Ink, Airbrush, and Eraser. The preview uses the same native raster painter as permanent Pencil and Airbrush pixels instead of approximating either tip with Compose line segments. It updates immediately for pressure dynamics, speed taper, opacity, and edge hardness; the Eraser uses a dark sample strip so its softness stays visible. Ink has separate light-pressure size and opacity floors, soft/balanced/firm response curves, and speed-taper strength. Airbrush exposes the equivalent spray-size and flow controls alongside spray-edge hardness. These values are stored independently for each built-in tip. The Pencil preview additionally moves from 0° to the observed 69° maximum and marks its configured shading transition. Pencil tilt calibration remains hover-based on devices that report stylus hover: hold the pen above the calibration square at the intended shading angle without touching the screen. In shading-switch mode the measured angle can become the point where side shading starts; in gradual mode it can become the full-shading angle.

In the shared Flutter Tip Studio, the pinned specimen uses a pressure ramp and sweeps through tilt for Pencil. Change the shading angle directly or hover over the calibration pad and choose **Use measured angle**. The angle travels with the brush settings and portable brush package. Pencil starts each contact on its point. Widening requires three consecutive tilt readings and uses the smallest of the three. Straightening narrows the tip immediately. Calibration and diagnostics still show raw input.

Drawing mode hides the Android navigation bar by default and uses transient-bar swipe behavior, preventing an ordinary canvas stroke at the bottom edge from immediately navigating away. The focused drawing mode setting can keep the navigation bar visible; gallery and settings screens always restore it.

Drawings follows the operating system's window orientation, including a locked landscape tablet. Opening a drawing holds the current viewport while its controls follow physical turns independently. Returning to the gallery restores the system policy.

On compact phone windows, portrait centers the top commands and bottom tip dock, leaving unused space on both sides. The two rails stay on their original physical edges as the phone turns. In reverse landscape the tips are on the left and the commands on the right, including when the phone flips directly between landscape orientations. In landscape each rail wraps the visible buttons and centers them within the safe height. The command rail scrolls vertically if needed. Ordered pins fill the space beside the fixed actions. Narrower windows show fewer swatches and restore the remaining slots as space returns. Hold a tip to expand side-by-side size and opacity sliders against the dock. They sit above the bottom dock in portrait and along the inside edge of a landscape rail. All controls respect safe system insets. Chrome hides only as the active pointer approaches an occupied edge and returns on lift, cancellation, or the transition to two-finger navigation. The explicit **Hide controls** action remains persistent until the small top-edge handle or Android Back restores it.

On tablets, the header and tools move with the device while the artwork stays in place. The tips sit on the left in wide landscape and along the bottom in portrait. Tablet tip previews stand vertically in a horizontal dock and run horizontally on a side rail. Each slot takes 44 logical pixels along the strip. Size and opacity values stay upright as the tablet turns.

Tap the current color to open **Colors**. Hex, the previous color and the current color stay at the top. **Wheel** edits hue around the rim. **Values** links the RGB and HSV sliders and number fields. **Harmony** puts hue and saturation on a full-color disc and brightness on the slider below it. Tap a suggested color to use it.

Tap the checkmark in the new color, submit a valid hex value, or tap outside the picker to accept. **X**, Back and Escape discard the draft and any pending history clear. Palette management and display preferences persist separately.

On the wide toolbar, the previous color moves into the first Recent slot when you choose new ink. Average swatches ease between samples. Tapping a swatch always picks its latest sampled color, even during the transition. Both effects respect reduced motion.

The picker shows **Recent colors**, **Average colors** and the active palette together. Use the recent count to choose 2–16 slots. Tap − or + beside **Average colors** to choose 1–10. One gives a coverage-weighted average of visible sampled artwork. Higher counts group similar colors. A drawing with fewer distinct colors can show fewer swatches. Empty paper contributes nothing. The counts are saved locally. The tablet toolbar can still switch between the two sources.

Tap **+** on the active palette to save the current color. Tap its name or **Palettes** to see all cards. Tap a card name to make it active. **Edit** reveals swatch removal, rename and deletion. The last palette stays available. Older saved swatches appear in **My palette**.

Hold on the canvas to use the eyedropper. **Original image colors** samples photo layers at full opacity for both the eyedropper and average colors. Paint layers keep their displayed opacity.

Adjust opens the compact Tip Studio for edge hardness, pressure-to-size, pressure-to-opacity, and optional speed taper. Tuning, size, and opacity are stored locally for each built-in tip; the eraser has its own remembered size, opacity, hardness, and dynamics.

## Planned extension points

Gesture routing can later add swipe actions, a quick menu, fullscreen toggle, and additional user mappings without adding work to the sample path.

Remote/air actions are intentionally outside the generic button path. Samsung's remote S Pen SDK is model-specific, and Xiaomi reserves long presses for system note/screenshot shortcuts; TipStroke targets short in-range/contact button presses through Android input APIs first.

Image scaling no longer has fixed 4× slider or 16× gesture ceilings. The slider expands its range after reaching the upper end; Half size/Double size allow repeated scaling, and pinch gestures preserve scales above the old ceiling. Scale values must remain positive and finite. Imported source pixels are preserved regardless of display size.

### Color-drop fill

Drag the current color circle onto the canvas to fill; tapping it still opens the
color picker. Both portrait and landscape circles support the gesture. The drop
uses the native inverse canvas transform, including zoom, rotation, and pan.
Fill targets the selected visible paint layer and respects the current selection.
Other layers are not boundary references. Image layers must be painted on a raster
layer instead. Color alpha is respected; tip size and tip opacity do not apply.

Drag a tip from the dock toward the canvas to fill with that tip in the
current color. Start across the strip to drag a tip or along it to scroll.
Drag the eraser to clear the connected area on the active paint layer. These
drops leave the equipped tool alone. Tip fills fit a single dab to the connected area, or a single stroke
along its long axis for elongated regions. The brush engine renders the mark
at up to 384 px per side and scales it to the fill. Pencil uses side shading. Manga dots and hatching use the same
size, spacing and canvas alignment as a drawn stroke, regardless of the
fill area. Dither keeps its checkerboard alignment. Selections and alpha lock
apply, and eraser drops require unlocked alpha. Each drop undoes in one step.

For uncertain outlines, choose **Tools → Bucket fill → Close outline gaps →
Ask about gaps**. Tap inside the area. TipStroke estimates the gap range
from the size of the surrounding space and the thickness of nearby strokes.
There is no width to choose in this mode. The same choice applies to color,
tip and eraser drops in this editor. Pick **Off** to disable gap handling
or choose **Close up to** for a fixed width without questions.

With gap handling enabled, TipStroke treats repeating spaces in dots,
hatching and pixel Dither as part of the outline, even at the default
1 px setting. These spaces stay transparent. **Ask about gaps** looks
for breaks in the pattern. A short break that matches the spacing can
blend into the texture. **Off** follows the actual pixels, including
open paths between dots.

Paint appears as the fill advances and pauses at each opening with unfilled
space beyond it. The canvas zooms to a ring around the opening. The dashed
line marks the proposed cut between loose tips or the direction of a narrow
opening. Complex shapes may need a wider barrier. Pan or pinch to inspect
the area. The ring stays in view. Tap **Recenter gap** to reset the zoom.
**Keep closed** stops the paint there. **Fill through** continues into the
next area and checks for further gaps. **Cancel fill** removes the entire
preview. The original view returns when you finish or cancel.

Review works on the active layer and does not draw permanent bridges.
A fitted brush previews its color first and applies its texture once the
final area is known. The completed fill undoes in one step. The detector
can still miss wide breaks or flag intentional narrow passages.

Settings → Fill animation controls the speed of the circular reveal. Drag right
for 1× (no animation) or left for 0.01× (25 seconds). The default 0.5× takes
500 ms. Above 0.5× each step removes 10 ms. Existing durations are preserved,
so the old 250 ms setting displays as 0.75×. At 1× and with Reduce Motion,
the editor skips the bloom and reveal and shows the paint as soon as the
calculation finishes. Animated fills ease into and out of the wave over at most
70 ms per end. Speed only changes display timing. Pausing the dragged color over the canvas for
125 ms starts one bounded preparation attempt; it pauses after approximately
150 ms of work until release. Movement away or cancellation discards speculative
work. A release in the same connected region reuses it, after revision and region
checks. Merely hovering never changes artwork or history.

In the shared Flutter editor a small bloom at the drop point gives feedback during preparation. Its visible radius carries into the full-resolution reveal. Large or detailed regions can still take time to calculate. Reduce Motion disables both effects. Cleanup reaches up to two softened pixels in all eight directions, including
diagonal corners. Recoloring replaces the old color contribution in premultiplied
RGBA, so translucent edges retain their coverage without an old-color rim. Solid
outlines stay intact. For opaque fills on clear pixels of ordinary unlocked
paint layers, a final check follows the reached edges into enclosed pockets
of up to 48 pixels. Outside the gap mask it accepts at most one fully blank
pixel per pocket. This also runs with Close gaps off and never restarts the
flood from a repaired pixel. Open lines still
allow the wave to escape into the connected background, making leaks visible.
A large spill is not discarded when it crosses the old 32 MiB preview limit.

Drawing, erasing, pan, zoom, rotation, and controls remain available. The fill
commits before its visual reveal, so subsequent strokes go above it and undo in
normal order (newest stroke, then fill). Editing an unrevealed tile shows that tile
immediately so the new mark or erasure is never hidden. Pencil previews are
independent of the fill effect. Edits during preparation trigger a recomputation
against completed strokes rather than overwriting newer work.

Stop animation (or Back) cancels pending preparation, or immediately shows an
already committed fill. Use Undo to remove a committed fill; newer strokes undo
first. Undo during preparation cancels that pending fill without undoing earlier
artwork. Saving/exporting during the reveal includes the complete fill and later
strokes. A drop outside the canvas, a transparent color, or an identical seed color
changes nothing.

**Drawing progress** records by default. An amber warning at 100 MB appears
beside Canvas actions and on Replay drawing progress. Open the replay to
dismiss it until the size doubles or change Recording settings for this drawing.
Gestures and pen → Drawing progress defaults sets the warning and recording
policy across drawings. Choose Keep all steps, Off, or a pause limit. Saved
steps remain available in all modes.

**Replay drawing progress** plays in place on the current canvas. Pan, pinch,
rotate or use the mouse or trackpad during playback or while paused. Closing
keeps the last view. Navigation does not change the recorded art or export.
Press Play
or scrub to an edit. Tap the drawing to hide or restore the controls.
Quick targets up to 15 seconds. Full visits every retained step. Custom
sets a duration from 1 to 3600 seconds. Timed playback can skip intermediate
steps to keep pace. Choosing a custom duration resets speed to 1×. The
multiplier changes both the displayed duration and the exported timing.
Full allows up to 4× (48 steps per second). Use the bottom bar to choose
GIF, MP4 or PNG ZIP, output size and filename, or share directly. Export
uses the full recording from first to last regardless of the scrub position.
GIF delays and video durations are rounded to format precision.

Per-drawing **Warn at** offers only thresholds above the saved recording
size, including earlier retained progress. If none remain, no new threshold
is required. Saving other settings preserves a dismissed reminder.

**Replay drawing progress → Export** returns to the canvas when rendering
starts. Continue drawing while the export runs. Only steps saved at the start
appear in the movie or sequence. Use the small export indicator to cancel.
Photos and Gallery save automatically. Tap Save or Share on the ready notice
to open the corresponding system picker. Keep TipStroke running until done.

Drawing-progress recording stores the applied image transform as a single edit. Intermediate poses and canvas navigation create no replay steps.

In **Layers**, tap a layer thumbnail or swipe right on a layer or a folder heading to extend the current selection. Swiping a partially selected folder includes every member, even while collapsed. Swipe again to remove the folder from a larger selection. Tap a folder name to select just that group. At least one layer always stays selected.

Hold and drag any selected row or fully selected folder heading to move the selection together. The drag label shows the layer count. Members keep their stacking order and whole folders remain separate. Drop individual layers together on a folder heading or member thumbnail to join that group. A selection containing a complete folder can only move between folders because groups cannot nest. Dragging an unselected row or a partially selected heading moves only that row or folder. Releasing outside the list cancels the move.

**Delete** removes the entire selection, including collapsed groups, in one undo step. Unlock selected layers before deleting. When all layers are selected, deleting them leaves a fresh blank layer. The only remaining layer cannot be deleted on its own.

With two or more unlocked layers selected, tap **Merge** to flatten their visible contents into one paint layer across all animation frames. The lowest selected layer supplies the name, ID and position. A merge spanning folders stays outside any remaining folder it would split. Nonadjacent selections can change how paint overlaps intervening layers. Hidden members of a mixed selection are omitted. An entirely hidden selection produces a hidden result. Photos become paint. Undo restores the original stack, group controls and selection together. A merge that would exceed the undo budget or remove a video overlay anchor stops before replacing layers.

Choose **Previews** to open **Layer previews**. The sample shows the active layer. Choose **Whole canvas** to see where marks sit on the page or **Artwork only** to fit each layer’s painted pixels. Empty layers keep the page shape. **Canvas color** follows the drawing’s paper color and opacity. **None** lets the panel show through. **Checkerboard**, **Black** and **White** provide fixed alternatives. The defaults are **Whole canvas** and **Canvas color**. These preferences apply across drawings and leave artwork, undo history and exports unchanged.

Layer dragging uses pointer positions in the stationary list container and a small floating name label. Rows and thumbnails stay fixed while targeting (except during edge scrolling), so a target cannot slide away beneath the pointer. The insertion guide follows the pointer rather than the grabbed row edge. Cancelling a drag leaves the order unchanged.

Swipe rows right or tap thumbnails to change the selection. With multiple layers selected, tap **Group** to gather them at the highest selected layer in their existing order. Tap the folder to select all members. The group eye hides or shows the whole group without changing individual visibility. Tap the percentage to adjust group opacity. It multiplies each member’s own opacity, including layers added later. Dragging shows just the slider and releasing creates one undo step. Ungrouping removes the group settings and restores each member’s own appearance.

Erasing applies each native segment to all selected paint layers and selected image masks, respecting the marquee in each target’s coordinates. Cancelling restores every target. A completed multi-layer erase is one bounded undo operation on the primary layer.

### Layer panel drag lifecycle and space

After a long press, the stationary layer-list container consumes movement in the
initial pointer pass, before the scrolling list can steal the gesture. Ordinary
swipes still scroll/select. Release and cancellation remove the floating label;
its placement uses a captured finite offset so cleared coordinates cannot reach
pixel rounding. Detached layout coordinates are ignored. The release handler is
refreshed with a lambda as the layer list changes, so adding/loading layers or a
previous reorder cannot leave release using an older captured drop resolver.

The layer overlay uses available safe height (up to 420 dp wide), with an explicit
Done action. Background color and opacity open from a scrolling list item. Layer
ordering buttons, duplicate and delete live in the manually opened settings dialog,
leaving the list free of a pinned settings footer.

### Responsive gallery and editor

Gallery headings and transfer actions scroll with the drawing grid. Thumbnails
use a shared height derived from the safe window height (100–220 dp), preserving
the artwork aspect ratio inside that frame. Short windows use smaller grid cells;
the heading/actions wrap with available width. Only the main gallery bar stays
fixed, leaving the grid usable in phone landscape and resized desktop windows.

Phone landscape uses narrow side rails rather than top toolbars. Floating adjustment panels open inward from the tip rail. Editor controls and overlays respect safe system insets; color and layer panels use available space without reserving a permanent canvas margin.

### Layer drag cues and canvas background color

The orange row outline follows the actual primary layer selection during a drag.
The source row stays visible but dimmed. A blue insertion guide with a dot appears
only on the name/control side; grouping outlines the target heading, row or thumbnail.
The header announces the pending action, and a compact floating name label leaves
the thumbnail targets visible. Crossing gaps in the thumbnail column never
creates an insertion guide or reorders on release.

Drags that start on the wheel or Harmony disc keep adjusting the color
until release, even outside the field. Swipe beside, above or below the field
to scroll the picker. In **Replace color**, only the active field stays visible from the picker during the drag. The canvas updates live. See [replacement controls](FLUTTER_PARITY.md#replace-color).

Canvas background color shares Wheel, Values and Harmony with tip color.
Changes appear live. Hex stays above the RGB and HSV controls. Background
opacity stays in this editor. The editor hides tip-specific image sampling,
palette, and history controls.

### Selection and Reference strokes

Tap **Select** to open the compact panel. The first picker offers Rectangle, Lasso, Ellipse, Polygon and Magic wand. For shapes other than Magic wand, the second offers New, Add, Subtract and Intersect. **Select all** covers the whole canvas. When moving or transforming paint, the handles and pivot fit the nontransparent pixels on the selected layers. Cancel or undo restores the full selection. A hand-drawn selection keeps its own margins and holes. An empty paint selection stays in place without opening a transform box. For a polygon, tap three or more corners and tap the first dot to close it. During a stylus rectangle or ellipse drag, hold a finger on the canvas to constrain it to a square or circle.

Choose **Select → Selection shape → Magic wand** and tap a visible paint layer.
Tap to add a connected area. Tap it again to remove just that area. Drag inside the selection to move it. The wand estimates color tolerance from nearby pixels, includes antialiased edges and cleans up small enclosed white or transparent slivers. With a pixel tip active it uses exact color matching and keeps single-pixel holes. The wand leaves the layer pixels untouched.

With a selection active, **Modify** brings back the two pickers. Use New to replace the selection, Add to join areas, Subtract to remove part of it, or Intersect to keep the overlap. You can start inside the current boundary. Completing the shape returns to the action row. **Done** leaves Modify without drawing another shape.

**Transform** opens the transform editor. **Copy** copies selected paint to new layers. **Deselect** clears only the boundary. **More** (•••) includes Invert selection, Cut to layer, Shadow pull, Erase selected pixels and Reference strokes when available. Use **More → Reselect previous area** after deselecting. For an image layer, open **More → Transform image** before selecting or **More → Crop image** after selecting.

Tap **Select** again to hide or reopen the panel. On phones, **Deselect** stays above the bottom dock when the panel is closed or you switch to a brush or eraser. You can still select and move artwork while it is hidden. The panel and move controls rotate with the phone.

Choose a paint layer under Select → More → Reference strokes, or choose Use as Reference
strokes in its layer settings. Its painted coverage constrains tip and eraser
strokes on the active paint layer. Keep that layer active to shade in place with
its transparency preserved, or select/add another paint layer to shade separately.
Soft source edges give proportional coverage on another layer. Geometric selections
further restrict painting. Source visibility and layer opacity do not change its
stored coverage. The source updates between strokes; reached source tiles are
frozen for the duration of a stroke. Turn off releases the reference independently
of Clear selection. Deleting the source releases it as well.

Reference strokes is transient editing state, not a saved mask or a permanent
layer relationship. Sources and destinations are paint layers; image erasing,
Color Drop and finger smudging require Reference strokes to be off. Color Drop
shows an explanation instead of filling outside the reference. Feathering and selection expansion are not included in this selection toolset.

Start dragging an existing selection with one finger. Once it moves, add a second finger to pinch, turn or translate the selection. Lift either finger to keep dragging with the other. Two fingers down before movement navigate the canvas, including while a previous move is waiting for placement. Selected image layers transform as whole images.

In Flutter, moving a raster selection keeps the original layer pixels available across drags, including when part of the selection leaves the canvas. Transparent areas show the paint beneath them. **Place selection** commits one undoable edit. **Cancel move** or Undo restores the original artwork, and an autosave taken during the preview retains the last committed placement.

### Select tool controls and layer clipping

On Android, tap the eraser icon in the dock to toggle Eraser. Hold it to open the
icon grid, slide onto a tool, and lift to choose it. The name appears immediately at the top center of the grid. The dock
shows the active tool icon and returns to the eraser icon when a tip is selected. Lift outside the grid to cancel. In Settings, turn off **Hold for
drawing tools** to open the grid with a tap instead.

While painting with a selection, tap **Deselect** or press Android Back to clear its boundary. In Select, tap **More → Reselect previous area** to restore it.

Hold a selection shape icon to recall the last area, including after deselecting and switching to
a new layer. One document-space region is retained; changing documents or
resizing the canvas resets recall. A normal brush/eraser switch keeps the current
selection boundary.

In layer settings, **Clip to layer** chooses another paint or image layer as live
coverage for already-painted content. The destination keeps all of its original
pixels, including newly drawn pixels outside the source. **None — show all pixels**
reveals them again. Soft source alpha and nested clipping are honored; source
visibility and its layer-opacity slider do not alter the coverage. Source image
transforms and erased areas do. Clip relationships use stable IDs, survive
reordering, and reject self-links/cycles. Deleting the source releases dependents.
Clip changes support undo/redo on the destination layer. This differs from
Reference strokes, which constrains pixels at painting time.

### Quick shapes

Rectangle and ellipse selections are unconstrained by default. While dragging,
place an additional finger on the canvas to constrain the marquee to a square or
circle, anchored at the drag's starting point in document space. Lifting that
finger restores the unconstrained proportions. The original pointer owns the
selection; lifting it commits even if the modifier finger is still down.

To straighten a hand-drawn shape, keep the drawing pointer in contact and still
for 650 ms at the end of the stroke. Recognized lines, circles, ellipses,
triangles, rectangles, and squares snap in the live preview, with a short haptic
confirmation. Near-circular and near-square outlines become exact circles and
squares. Rectangles may be rotated; ellipse fitting uses document axes. Draw an
arrow in one continuous stroke: tail → tip → first wing → tip → second wing.
Hold at its end to regularize the shaft and make the two wings symmetric.
The easier arrow shortcut is to draw a line, hold until it snaps, then tap the
canvas with an extra finger while keeping the pen down. This adds a symmetric
arrowhead which remains after the finger lifts.

Unrecognized strokes and tiny marks stay freehand. After snapping, keep the pen
down and drag: lines and arrows keep their starting point anchored while their
endpoint follows the pen; circles, ellipses, rectangles, squares and triangles
scale uniformly and rotate about their fitted bounding-box center. Circles stay
circular and squares stay square. The adjustment starts from the original fit,
without a jump or cumulative drift. Lift to commit the final shape as one undo
step. Cancellation discards the entire provisional shape. Editing is available
before lift; committed artwork remains raster pixels.

Quick shapes retain the active tip, color, selection,
and raster history semantics. Open shapes retain sampled pressure and tilt;
closed shapes use average contact pressure/tilt and no speed taper so a loop has
no pen-down/lift-off seam. Pencil, Ink, Airbrush, single-layer Eraser, Pixel,
and Shade use their existing raster painters. The dedicated pixel Line tool
already constrains its stroke and does not run recognition. Multi-layer erase
retains its existing freehand gesture. Finger drawing and mouse drawing also
support hold-to-shape; adding a second finger during finger drawing still cancels
the mark for navigation. An extra finger never ends an active stylus stroke.

## Photo editing

The Layers button shows the active position and total in Japanese numerals. For example, 三 / 五 means the third layer from the bottom in a stack of five.

### Clone Stamp

Choose **Tools → Clone Stamp**. The first contact sets the source. Drag to refine it before lifting. The white crosshair shows the sample, the coral ring shows the destination, and the dashed line connects them. Tap **Set source** to pick again. Adjust **Size** in document pixels and **Opacity** in the bottom toolbar.

- Open the magnifier for a closer view of the source. **All visible** samples the composited drawing, including visible paper. Add an empty layer and paint there to preserve the original. **Current layer** uses the active layer alone and skips transparent pixels.
- With **Aligned** on, the source follows the brush at the same offset across strokes. Turn it off to start each new stroke from the original point.
- Each stroke reads pixels as they were at contact, so dragging over the source cannot feed new pixels back into that stroke. The tool respects selections and locks. On photos it uses the existing retouch overlay. Undo removes one stroke. **Done** returns to drawing.

### Blur and Pixelate

Select the paint or image layer you want to edit. In **Tools**, choose **Blur** to soften detail or **Pixelate** to average colors into square blocks. Tap or drag over the area. A selection limits where the tool writes. Hold the tool button for **Size** and **Strength**. Size has the same upper range as drawing tips. Strength runs from 0% (no change) to 100% (full local average). Raising it increases both the blend and the blur radius or square block size without widening the stroke. A blur samples up to 255 × 255 pixels and a mosaic block spans up to 255 pixels. Each tool remembers its settings.

One stroke samples the original pixels across its entire path. Lift and paint again to apply another pass. Undo removes one stroke. On an image layer, **Reset image retouching** removes all Blur, Pixelate, Smudge and Color push edits on that image cel. The editable project keeps the original photo.

### Smudge or push colors on an image

Tap **Layers** and select the **Image** row, even if a blank paint layer sits above it. Close Layers, open the toolbox and choose **Smudge** or **Color push**. Drag across the image. These tools change colors within the image while preserving its transparency, masks and original file.

| 1. Open Layers | 2. Select the image | 3. Open Tools |
| --- | --- | --- |
| ![Layers](smudge/layers.png) | ![Image row](smudge/image.png) | ![Toolbox](smudge/tools.png) |
| **4. Choose Smudge** | **5. Drag on the image** | **6. Reset if needed** |
| ![Smudge and Color push](smudge/smudge.png) | ![Smudged image](smudge/result.png) | ![Reset edits](smudge/reset.png) |

Undo removes individual strokes. To remove all color edits on the current image cel, expand its layer settings and tap **Reset image retouching**. This works after reopening and preserves the crop and placement.

### Painting on an imported image

To draw directly on an imported photo with ordinary brushes, expand the image layer and choose **Options → Convert to paint**. Confirm to keep the canvas pixels on every frame, including the current crop, transform and mask. Opacity and blend mode remain adjustable. Undo restores the editable image during the session. The converted layer reuses the rendered tiles. The encoded source and masks can leave memory once undo history and other layers release them.

The Layers **＋ Layer** button immediately creates a paint layer; **Import image** creates an image layer. On Android and iOS, **Gallery → Settings → Image import picker** saves your choice of Photos (default) or Files for layer images and brush shape/grain images. Android uses the system document picker on devices without a photo picker. Expand the image layer and choose **Move, resize or rotate image**, or **Options → Transform image**. For numeric placement and mask controls, use **Options → Edit image values and mask**.

**Move** drags the image. Pull a white corner dot to scale proportionally. Drag the circular handle below the image to rotate. Drag outside the frame in Move to pan the canvas. When the image nearly fills the screen, drag and hold the translucent thumbstick to pan. Push farther to pan faster. Tap it to fit the canvas.

**Crop** lets you drag out a rectangle, move it or resize its corners. **Clear crop** reveals the full image again. Adjust opacity on the bottom toolbar or tap the droplet to show the slider on compact screens. Opacity affects every frame of the layer. The crop and position follow the current image cel. The checkmark applies the changes as one undo step. Switching tools or opening Layers also finishes the edit. The X, Back or Undo discards the preview.

**Warp** moves control points on a 1×1, 2×2, 4×4 or 8×8 grid. Open **More image actions** for the other tools. **Stretch** scales along the image axes. **Distort** moves a corner with perspective. **Push** moves a local area, **Bulge** enlarges features and **Pinch** shrinks them. **Area** adjusts the radius relative to image height. A circle shows the radius while dragging.

Optional **Image snapping** aligns image bounds to canvas/visible photo edges and centers within 10 screen dp, and rotation to 15-degree increments or another visible photo's angle within 3 degrees. Unsnapped gesture coordinates are retained so magnets release smoothly. Snapping applies to image edits in Move. The canvas follows its own rotation lock. Reset restores the initial pose, crop, opacity and sampling. Flip horizontal, Flip vertical, Rotate 45° and Fit to canvas share the pending edit. Fit preserves the current proportions, rotation and deformation and centers the resulting bounds within the canvas. Bilinear switches to Nearest neighbor when disabled; it is saved with each image transform.

For composites, import the source photos as separate layers, lower opacity to align landmarks, reshape with Push/Bulge/Pinch, finish editing, and erase unwanted image regions. Draw the reference on a paint layer above. This is manual compositing; it does not generate missing anatomy or blend two subjects automatically.

Tap the chevron to collapse or expand a group. Hold its heading to move all members together, even when collapsed. Drop at an indented line to insert at that exact position inside the group. Full-width lines place the layer outside. Dropping on a member thumbnail or name joins the group there. Releasing outside the list cancels the move.
The blue line is drawn at that destination slot using measured item positions and heights. Releasing commits the placement shown by the preview.

## iPhone and iPad input

The native iOS port consumes coalesced UIKit touches directly. One finger draws
by default; tip settings can disable finger drawing for Pencil use. A second
finger cancels provisional finger pixels before native pan/pinch navigation.
Pencil input takes priority over finger painting. Reported final Pencil force
controls width; estimated/unavailable force uses a constant fallback. Pencil
USB-C and fingers therefore remain usable without pressure hardware.

The first port includes Pencil, Ink and transparent Eraser; size/opacity, native
color picking, undo/redo buttons, fit, and Pencil double-tap eraser switching.
It does not yet implement tilt, hover, predicted touches, late force correction,
Pencil Pro squeeze/roll, rotation gestures or Android gesture preferences. Resizing
or rotating the window refits the document without altering its pixels. All tools
stay within the safe area; layer and tip controls open as system sheets.

While drawing, the status bar is hidden; swiping from the edge reveals system bars temporarily. The navigation-bar preference remains independent. Leaving the editor restores system bars. Phone landscape places the timeline at the bottom edge and the main controls close to the top, retaining cutout insets.

Image Uniform → Snap → Options saves angle spacing (5°, 15°, 30°, 45°, or 90°) and snap strength. Edges, centers, and corners align with the canvas and visible images. Strength controls the capture distance in screen space and the angular tolerance; movement accumulates against the unsnapped transform so dragging away releases the snap without a sticky offset. Snapping remains optional.

In the shared editor, open Tools and choose Smudge. It works with a stylus, primary mouse button, or a finger when touch drawing is enabled, independently of the finger-smudge gesture setting. It edits the selected raster layer, uses tool size/opacity and Settings → Smudge strength, and creates one undo step per gesture. A second finger hands touch smudging to navigation; extra fingers do not take over a pen stroke. Interrupted gestures finalize their existing changes as one undoable action.

## Selected-pixel transforms

Select raster pixels, then choose **Move selected pixels** or **Transform selected pixels**. Both open the same full transform toolbar; the selection-construction controls hide until Apply or Cancel. Uniform and Freeform resize using corner handles; dragging away from a handle moves the selection. Distort edits perspective corners. Warp exposes 2×2, 4×4, and 8×8 control grids; Push/Bulge/Pinch provide local deformation with an area-size slider. All handles use native MotionEvent input. Two-pointer interruption cancels the current selection drag. The grid presets do not discard existing deformation; foldover-producing moves are rejected.

Flip horizontal, Flip vertical, Rotate 45°, a rotation slider, Fit to canvas, Reset, and Bilinear/Nearest neighbor apply to selected raster layers together. The Exact size icon expands rotation and width/height percentage fields (1–800%, linked in Uniform mode); opening it reads the current preview size. Fit preserves proportions and centers the transformed bounds (within the existing 800% selection scale limit). Reset restores the session's original geometry. **Apply** resamples once from the original sparse selection snapshots; **Cancel**, Back, or closing leaves artwork unchanged. Pixels outside the canvas are cropped on Apply and restored by undo. The edit and transformed selection boundary share one grouped undo step. Boolean selection holes remain excluded. Image-layer selections still constrain the erase mask; whole images use their non-destructive image transforms.

## Tip selection and favorites

Tap a swatch to equip it. Tap the active swatch or hold any swatch to open the tip
picker for its slot. A selection updates the preview in place. The dock shows as
many slots as fit along its measured axis and remembers hidden slots across layout
changes. The picker opens the full library for creation, import and editing.
Tap Select to start a selection. Inside Select, Move selected pixels opens the transform controls for a paint selection. An image layer offers Transform image. Drawing tools contains erasing,
smudging, eligible pixel tools, and Tip Studio. Adjust retains the compact phone's
size/opacity toggle; custom-tip studio adjustment opens its saved definition.

Favorite cells show native stroke thumbnails. The fixed dock actions use icons.
Tip action names appear after 650 ms of stylus/mouse hover and cancel on exit.
Touch users can hold an icon for its label. The label appears beside a vertical
dock or above a horizontal control and stays inside the window. Tip Studio and
creator sliders show minimum/maximum stroke samples at their endpoints; tapping
or hovering an endpoint reveals its value without changing the setting.

Custom tip input and the studio's drawing/source pads use native MotionEvents.
The new renderer bypasses Jetpack Ink and incrementally stamps shape/grain masks
into sparse tiles. Shape-hold snapping is disabled for custom stamp strokes so it
does not replace scattered or textured marks with fitted geometry. The native
studio pad supports stylus pressure/tilt and full-pressure finger drawing.


The canvas toolbar uses icons for fit, export, resize, animation, and diagnostics.
The media timeline uses 48 dp icon actions for import, editing, playback, drawing
controls, timing, and close. Stylus/mouse hover and touch long-press show action
names; accessibility descriptions retain those names. Clip names, timestamps,
and dialog confirmations remain text.

### Size units

Open **Brush size unit** in Settings or the canvas three-dot menu to choose Canvas pixels or Screen size (dp on Android, points on iOS). The choice persists
locally across canvases for regular/custom brushes and eraser. Screen size converts
to document pixels using display density and camera zoom at touch-down; the current
stroke keeps that resolved size even if controls change. Hover and size-adjustment
previews use the same conversion. Pixel tips round the converted diameter to 1–32 whole canvas pixels. Smudge uses canvas pixels.


Input diagnostics are disabled in the MotionEvent path when the debug overlay is
off. With the overlay on, counters are sampled per event but Compose notifications
are limited to 10 Hz. Camera/zoom and memory notifications remain independent.

Pencil and ordinary eraser events append their full pressure/timestamp samples
immediately; raster updates process a display frame's accumulated samples together.
Pen-up flushes the remaining samples before commit. Cancellation removes the queued
frame so no paint/erase can appear after the gesture is cancelled. Jetpack Ink still
receives native input directly and independently of this raster batching.

Long-press frame reordering shows a floating thumbnail following the pointer,
dims the source frame, and marks the insertion edge at the destination. Dropping
uses that same destination index; cancelling leaves frame order unchanged.

Polygon selection places one connected corner per tap. After at least three
corners, tap the larger first dot to close and apply the current selection
operation. Switching tools or leaving selection mode cancels an unfinished
polygon. Vertices and lines remain in the native canvas overlay.

Add/subtract/intersect selection gestures retain the existing selection outline
while the new region is drafted. Commit replaces both outlines with the combined
result; cancellation restores the prior selection.

Drawing on an uncovered imported-video time automatically creates the drawing
cel on the drawing-FPS grid and routes the initiating touch into that cel. This
preserves the displayed media cursor and avoids another decoder seek. Scrubbing,
panning, selection, erasing and smudging do not create blank cels. Manual Add
remains available for deliberate empty drawings.

Selected Smudge consumes its native finger/pen stream before Ink motion prediction;
its raster-only input does not feed the predictor. Smudge size is a diameter in
document pixels, consistently used by finger, pen, and hover outlines. Its separate
2–192 px control reflects the existing bounded patch engine (96 px maximum radius)
and no longer advertises the much larger painting-tip range or silently expands
the radius by 0.7 times the displayed diameter.
Automatic cel creation uses the drawing-grid interval containing the current
video cursor, rather than rounding ahead to a cel that has not started yet.

The media timeline playback row includes previous/next drawing steps, add drawing, add photo/video and clip editing. These actions remain available with the details collapsed; the row scrolls horizontally on narrow screens.

On tablets, the expanded animation timeline gives frames a full row with larger thumbnails. On narrower tablets the timing and onion skin controls sit beside the scrubber. The timeline sits above the bottom brush toolbar, or along the bottom of the canvas beside vertical tool rails. Tap the chevron or drag the timeline up to expand it and down to collapse it. The panel follows your finger. Reverse before lifting to change direction, or flick to finish. Turning a landscape tablet upright keeps the timeline clear of both the tip dock and the selection panel. Opening the size and opacity sliders, expanding the timeline or switching to Motion guides reserves space for the actual control heights. The frame strip scrolls the active frame into view when its width changes. On phones, open adjustment/selection panels reserve the measured timeline height above the bottom toolbar.

Export progress and completion share one compact, rounded top notice. Successful exports clear after 1.8 seconds; other notices allow six seconds to read, respecting Android accessibility timeout preferences. Tap a completed notice to dismiss it.

Colors embedded in the top toolbar share its surface, without a second pill or border. The standalone portrait color shelf retains its own background.

### Transform toolbar icons

The image toolbar floats above the bottom safe area. It replaces the bottom drawing controls and temporarily hides the timeline. Wide layouts display tool names and the opacity slider. In landscape the side rail remains available when space permits.

The raster-selection transform toolbar shows Freeform, Uniform, Distort and Warp in the first row. Push, Bulge and Pinch live under More tools. The second row contains flip, rotate, fit, interpolation and reset icons. Interpolation opens a Nearest neighbor/Bilinear menu. Exact size and arbitrary selection rotation are expandable. Tool rows scroll horizontally on narrow screens.

Media timeline playback keeps drawing coverage cached across raster cel decoding and
eviction: only artwork edits change the content revision. Hardware-video scrubbing
keeps the requested cursor position in the controls while retaining the current
raster overlay until the latest video seek completes. Loading feedback reserves a
fixed-height slot so repeated seeks cannot move the scrubber under the finger.

## Blend-mode comparisons

Drag vertically on **Blend** in an expanded layer, or tap it to open the
five-row wheel near the lower-right corner. The wheel leaves room for the
brush bar. The other controls hide while you compare the centred mode on
the drawing. A quick flick coasts to a stop. Touch the wheel to stop it or
reverse direction. Normal and Luminosity are the two ends. Reduced motion
turns off coasting and animated snapping.

When the wheel settles, Layers returns alongside the open wheel. The centred
mode is still a draft. Drag the wheel again or tap another mode to keep
comparing. The two circles show how the mode mixes two colours.

Tap outside the wheel and Blend row to keep the draft. During a flick, the
tap stops the wheel and keeps the mode under the centre at contact.
A tap outside Layers also closes the panel. It fades in place without
expanding into the wheel’s space. Back or an interrupted gesture discards
the entire session. All drags together add one undo step if the mode changed.
In Layer settings the selection stays in the draft until **Apply**.

Only the latest centre each frame reaches the canvas. For multi-tile drawings,
the [preview](../lib/blend_preview.dart) caches the visible layer sources once,
including masks and linked colours. It samples down to fit a 16 MiB texture
budget. The editor uses its regular compositor for single tiles, live media,
onion skins, cache fallback and the accepted full-resolution result.

## Apple shared-controls integration

UIKit continues to consume all real/coalesced samples directly. At stroke start,
`CanvasView` captures an immutable shared `NativeBrush`; pressure curves and tilt
response use the same core rules as Android. Pencil altitude becomes tilt measured
from upright. Native rendering remains distinct: no Jetpack Ink texture parity is
claimed. Compose panels exchange coarse settings and never receive touch samples.
A finger long-press cancels provisional paint before sampling composite color.
Command-Z, Shift-Command-Z and Command-0 provide undo, redo and fit on iPad keyboards.

## Native iOS tool adapters

The Tools sheet selects fill, smudge, pixel pencil/line/dither, geometric shapes,
selection shapes and move. Pencil hold invokes core quick-shape recognition;
finger hold retains eyedropper priority. Selections constrain raster edits and
transforms; shape commits, smudge gestures and transforms each create one bounded
undo transaction. Fill currently uses a fixed tolerance of 24, prepares on the
project worker and pauses editing until publication. Android's color-drop gesture,
progressive reveal and concurrent-fill editing are not yet reproduced on Apple.
Pencil pressure/tilt and stamping remain outside cross-platform UI state.

### New drawing paper browser

Android and iOS use a shared paper-stack preview on the left and a snapping size
list on the right. Swiping the list selects the sheet nearest its center; tapping
a size or a favorite shortcut selects it directly. Sheets retain their aspect
ratios and show exact pixel dimensions. Every sheet uses the same pixel-to-preview scale, fitted to the largest width
and height in the stack. Pixel-art sheets remain genuinely small: a 16 × 16
sheet has half the width and height, and one quarter the area, of a 32 × 32
sheet. Selecting a different preset does not change the scale.

Pin this size adds the selected preset to one non-scrolling shortcut row. Capacity
is calculated from the actual picker width (104 dp minimum per shortcut plus an
8 dp gap, up to eight). A full row disables adding pins; existing pins can always
be removed. Narrowing the window hides overflow pins without deleting them;
widening restores them. Favorites are local device preferences and do not change
the default size. Custom sizes can be saved, pinned, and removed; removing a
custom preset also removes its shortcut. Create remains an explicit action after
choosing the name and size.

### Compact layer controls

Layer positions start at 一 at the bottom and update after a move. An optional name stays with the artwork. Hold a layer row and release without dragging, or tap **…**, for labeled actions. Choose **Rename** to edit the name in place. Done or leaving the field commits a nonblank name. Tap the blend and percentage line to expand the layer controls.

- **Select pixels** selects painted pixels of the current cel, including separate areas. **Copy** keeps the cel in this drawing until replaced, closed or released under memory pressure. **Paste as layer** adds a new layer at the current frame. **Duplicate** keeps the full layer.
- **Fill layer** uses the current color. With **Alpha lock**, it recolors only existing coverage. **Invert** preserves opacity. **Clear layer** removes paint.
- **Add mask** creates a white paint layer named Mask with display opacity at zero. Erase on Mask to hide parts of the linked layer, or paint to reveal them. Its coverage is shared across frames. The mask counts as a layer and uses the same link as **Clipping mask**, which takes coverage from the layer below. Large masks and fills must fit the undo budget.
- **Merge down** flattens into the layer below. **Combine down** groups the pair for separate editing.

**Clip to layer** uses the existing rows and thumbnails in Layers. Tap an eligible row to use its alpha. The linked layer is marked, and the source layer and circular links are disabled. Use Remove clip to unlink or Cancel clipping to keep the current source. When opened from Layer settings, pending edits return with you and stay pending until Apply.

Expanded settings show blend/opacity and image scale without a repeated name.
The Layers popup uses the same translucent background as the canvas controls. Tap **Blend** to [compare modes on the canvas](#blend-mode-comparisons).
Dragging a layer or group opacity slider leaves only the slider and its translucent
background visible over the live canvas. Release to commit the change
or cancel to restore the previous opacity. Both bring back the full popup.
Image placement uses the scale slider, canvas transform, fit and original-size
actions; half/double scale buttons are no longer shown.

Layer action icons and canvas toolbar actions expose their names after a 650 ms
mouse/stylus hover. Layer actions also support touch-and-hold hints. Duplicate
uses a stacked-add symbol to distinguish it from clipboard copy.
Android action buttons in gallery dialogs, export, brush management, animation,
transforms and diagnostics follow the same icon/hover-label convention. Format
choices, category names and numeric values remain text. Hover hints do not
activate the action; icon-only controls keep descriptive accessibility labels.

### Lasso fill (Android)

Choose **Drawing tools → Lasso fill**, then draw an area with the pen (or the
configured drawing pointer). The current tip connects straight back to the start;
the closed polygon fills live with the current color and opacity. Retracing can
remove preview coverage before release. Self intersections use even-odd coverage.
Pressure and brush size/texture do not affect the fill. Existing selections and
reference-stroke constraints still clip the result.

The native preview holds samples without painting permanent tiles. Pen-up commits
only intersecting sparse tiles as one undoable edit; cancellation discards the
preview. Process recordings store exact raster patches so existing recording
renderers remain compatible. This tool does not create a selection or vector layer.

### Temporary brush aids (Android)

**Drawing tools → Brush aids → Paint inside** temporarily locks brush strokes to existing paint
on the active layer, including soft edge alpha. It is a session setting shared by
brushes, not a change to the saved preset. Toggle it again to paint freely. It does
not choose a connected color region: use a selection when shading just one shape.
The native reference-coverage adapter captures reached tile alpha before edits;
transparent pixels cannot become paint. It takes precedence over Reference strokes
while enabled. Pixel tools, lasso fill and erasing use the same coverage constraint;
smudge is independent.

**Elastic line** is another temporary Brush aids toggle. Draw with any brush, pause for
650 ms without lifting, then drag to bend the smoothed curve between fixed endpoints.
Lift to commit; cancellation discards it. Strokes shorter than 24 screen dp remain
ordinary marks. This replaces shape recognition while enabled, and does not affect
lasso fill. Geometry fitting and bending live in core; native samples and previews
stay on Android. Paint inside and selections also constrain elastic strokes.

**Mirror wheel** under Drawing tools → Brush aids offers Off, a two-sided horizontal reflection, or 4/6/8/12
radial copies. It defaults to the document center; **Place mirror center…** consumes
the next drawing-pointer tap to reposition the visible crosshair. Copies preview
natively and commit together as one undo operation. Selection/Paint inside clips
remain in document coordinates. Only copy footprints allocate tiles; recordings
use exact patches. This session setting applies to raster brushes and lasso fill,
not imported-image masks or smudge.

**Calligraphy** is a built-in brush tip. The flattened nib sits at a 35° angle:
rising strokes along the nib make fine hairlines, while strokes across the nib
lay down broad ink. Pressure varies the width and keeps the ink solid. Choose
it in the Tip library and adjust size and color as with other tips.

**Color push** is a local raster warp, separate from Smudge. Size sets its circular
diameter (up to 192 document pixels); Strength controls displacement. Native input
coalesces work to display frames and resamples only a bounded patch with
premultiplied-alpha bilinear interpolation. Selection boundaries protect destination
pixels. One gesture is one undo; cancellation restores the reached tiles. It does
not use brush paint, Paint inside, Elastic line, or Mirror wheel. Fast jumps have
bounded displacement to avoid severe distortion.

### Shadow pull (Android selection action)

Select painted pixels on the active paint layer, then choose **More → Shadow pull** in
Select. Drag anywhere on the canvas to offset a tinted silhouette
behind the original pixels. The current color and opacity define the shadow;
release commits one raster edit, Undo while armed cancels, and pointer cancellation
leaves the layer untouched. The selection is the source mask, not a destination
clip, so the shadow may extend beyond it. Existing layer clips/blends still apply.

The adapter captures selected sparse tiles once and redraws their translated tint
as a native preview. It never changes source pixels while dragging. Commit writes
only destination tiles, behind existing paint on the same layer. No shadow layer,
vector effect, or document-schema change is introduced. Fully opaque backgrounds
on that layer hide the shadow; use a separate paint layer for the subject.

Brush aids share a reusable Compose control in `:shared-ui`. The Tools button
shows an active state whenever an aid is enabled; aids are not stored in presets.

### Magnetic perspective rulers

Drawing tools → Brush aids offers one- and two-point rulers and vanishing-point placement.
Pan/zoom out before placing points beyond the document. One-point snapping chooses
horizontal, vertical, or the ray toward its vanishing point. Two-point snapping
chooses vertical or either vanishing-point ray. After 4 screen dp of movement the
chosen guide stays locked until lift. Guides are transient and never exported.
Native samples are projected through core geometry and previewed on the native
canvas; selection, undo, and brush pressure still apply. Rulers take priority over
Elastic line and do not constrain lasso fill, Color push, or Smudge.

### Blur and bloom

Layers → Layer options → Blur & bloom adjusts a visible paint or imported image layer. Drag the
bottom slider to see the effect on the canvas. Motion has a separate orientation
slider and a reach of up to 128 document pixels. Gaussian, Perspective and Bloom
reach up to 32 pixels. Slider feedback uses a bounded copy of the original layer.
Apply processes full-resolution tiles with neighboring pixels at their edges.
The current selection limits which pixels change. On images, Apply creates a paint
layer above the original and hides the original image or its current cel.
Cancel discards the preview. Both platforms keep the edit undoable.

Tap a quick color in the fixed toolbar grid to select it. Drag
the current brush-color button onto a region to fill it. In Layers, tap a name
once to select the layer and again to rename it.

### Colorize mask

Drawing tools → Colorize mask → Create mask creates ordinary sparse raster output and hints
layers linked to the active line-art layer. Draw opaque color scribbles on hints;
reopen the action to Preview and Apply. Edit hints reopens the same saved hints layer.
Magenta is reserved as the transparent hint color. Hint editing switches to Ink and
disables brush aids/selection clipping so an empty hints layer can receive strokes.
Keep line art transparent or use Multiply to see color beneath paper-white artwork.

The bounded core solver propagates multiple color seeds through ink-separated
regions, with optional gap closure and an ink threshold. Unseeded disconnected
regions remain empty. Unlike Krita's complete implementation, analysis is limited
to 1024 pixels on the longest side; fine linework on larger documents may need more
hints or reduced gap closure. Output remains native-sized sparse raster tiles.
Generation runs off-thread, validates all three layer revisions, and never paints
on line art or hints. Apply replaces generated color as one undoable raster edit
and hides the hints; Cancel leaves the artwork unchanged. Saved metadata retains
input layer IDs and settings for later regeneration. Missing input layers report
an error while retaining the last generated artwork. Generation is currently for
still drawings only. Imported image line art must first be on a paint layer.

On iOS, Lasso fill uses a native display-link preview: only reached sparse tiles are
restored from the stroke transaction before the even-odd polygon is repainted.
Lifting commits one undo entry; cancellation restores the original tiles.
iOS Drawing tools → Brush aids exposes temporary Paint inside. It uses source-atop for
all native brush/stamp paths, preserves soft alpha, and takes priority over the
reference layer. It is session state, separate from saved layer alpha lock.
iOS Elastic line fits the shared bounded quadratic after a 650 ms hold. Dragging
bends it with fixed endpoints; native stamp brushes retain their tip/grain.
iOS Mirror wheel repeats native brush geometry inside one tile transaction, while
selection/reference clips remain in document coordinates. Drawing tools → Brush aids →
Mirror wheel offers Off/2/4/6/8/12 copies and next-touch center placement.
iOS Select → More → Shadow pull captures selected sparse pixels once. Drag
previews a current-color shadow behind pixels on the same layer. Lift commits;
Cancel/Undo restores the transaction. Opaque paint on that layer hides shadows.
iOS Color push runs once per display frame with a maximum 96 px radius. It uses
the shared inverse-warp falloff and premultiplied bilinear samples, clips writes
to the selection, and keeps a single cancellable undo transaction.
iOS magnetic perspective uses the shared direction-lock solver on native samples
before raster/stamp painting. One/two-point guides and placement live under Brush
aids, retain positions when disabled, and override hold-to-fit while active.
iOS Blur & bloom runs the shared filter engine on a worker queue with tile halos.
Gaussian, Motion, Perspective and Bloom expose radius and their relevant controls.
Preview uses an immutable snapshot; Apply commits one bounded transaction and
Cancel leaves the document untouched. Selection stays in document coordinates.
iOS Colorize mask creates saved output below line art and editable hints above.
Drawing tools → Colorize mask can reopen hints, set magenta transparent seeds, preview
shared bounded region propagation, and apply with a single compound undo entry.
It supports still drawings, gap 0–4 and ink threshold 0.02–1. Generation runs off
the input thread and uses at most a 1024×1024 analysis grid.
iOS tools are grouped into Paint tools, Shapes and Select an area.
Shadow pull and point placement show a temporary cancellable prompt. Perspective
settings also accept document-coordinate vanishing points outside the canvas.

## Floating canvas preview and image references

Choose **Canvas actions → Add image reference** for each picture you want to
keep in view. There is no fixed count limit. Each reference uses the same move,
resize, tuck, restore and trash gestures as the canvas preview. Its drop uses
a dominant color sampled from the image. When an edge is full, the next preview stays
afloat. Rotating or resizing keeps the earliest tucked previews in place and
returns excess previews to floating windows. They stay open until you dismiss
or tuck them again. References stay in the current editor session and
never enter the layer stack, undo history, saved drawing or export.

Choose **Canvas preview** from **More canvas actions** to see the whole drawing
while keeping the main canvas zoomed in. Drag the artwork to move the preview.
Spread or pinch two fingers on the window to resize it around its center.
Dragging any corner also preserves the proportions, even when pulling straight
up or sideways. Lift both fingers before moving it again. Pinching on the
exposed canvas still controls the camera.

To tuck the preview, push it sideways past either edge and release. Holding
still or sliding vertically along an edge keeps it open. Tap the drop to
restore the last size. To choose another size, pull inward until the window
forms, then keep pulling to enlarge it. Lift to keep that size or slide back
to the drop before lifting to leave it tucked.

The tab uses one flat color from the drawing
color shelf, adjusted for contrast with the paper. Pulling it inward stretches
the tab and reveals the cached thumbnail as it grows into a rounded rectangle.
Its touch area is 44 × 48 logical pixels, extended to 64 × 60 on Android so you
can start a pull farther inside the screen.

Android may limit gesture exclusions. TipStroke requests the canvas edges while
the editor is active and prioritizes tucked handles. System Back still
dismisses menus, restores hidden controls and cancels active edits. Use the
editor's Back arrow to return to Drawings on Android.

During a move, a trash target appears at the bottom. Holding the preview over
it fills the circle with the artwork and lifts the lid. Dragging away reverses the effect and
a cancelled gesture keeps the preview open. Release over the bin to dismiss the
preview, or choose **Hide canvas preview** in the menu. Both actions affect only
the editor overlay. While drawing, the visible preview reuses the main canvas's
cached stroke tiles at up to 20 updates per second. It skips work when tucked.
The full thumbnail refreshes after each edit. The temporary view can include
onion skins and may miss uncached tiles until the final refresh.

Landscape phone size and opacity controls share a pair of vertical tracks along the tip rail. Portrait keeps paired horizontal tracks above the tips.

Gallery cards update after saves and when returning to the app. Missing, damaged or stale thumbnails rebuild automatically as cards come into view. The gallery reads the saved page dimensions and orientation to size the card while the preview loads. Existing drawings may take a moment to refresh on first view after upgrading.

In an open gallery preview, press and hold the artwork to replay the recorded drawing process once. TipStroke samples up to 48 steps, including the first and last, at a maximum of 256 pixels per side. The replay lasts up to six seconds and returns to the still or animation. Closing the preview releases the replay frames. No replay GIF is saved.

Pinch inward anywhere in the gallery or spread across different drawings to resize cards. The gallery remembers the result. Select and Reorder keep the same card positions. As you drag, drawings resize and move between columns to fill the width while keeping their saved order. Pinch outward on a drawing to inspect it. Release below half the fitted preview size to return to the grid. At or above that threshold the artwork takes over the screen in place and accepts further zoom. Pinching below half size again or closing the preview returns to the same gallery position.

On wide landscape tablets, Back and Export sit beside the tip rail. The rail has its own top and bottom margins. In full screen and split view, the header leaves the center clear for the Android window handle when both groups fit. Narrow panes use an icon for Layers and move Export to Canvas actions. Regular title bars, camera cutouts and system bars retain their clearance. When the header moves to another edge, the controls respect the caption inset. **Replace color** hides inactive editor controls until you apply or cancel. On tablets it keeps the header and tip dock space measured so the replacement bar and settings stay in place as you rotate. Its drawing preview still spans the full canvas.

Toolbar panels such as Drawing tools, Layers, Colors, Export and Canvas actions open in the space between controls. Placement follows the current dock, including open sliders, and the timeline through rotation. On small windows the panel can use more of the screen when the available width or height would make its controls hard to use.

On screens with enough space beside a reported camera cutout, the header places Layers to the left of the camera and color and history controls to its right. Wider notches and floating cutouts retain the safe inset. The editor keeps the larger of that inset and the bottom of a reported central obstruction. It never infers room beside a camera from a phone model.

On Android 12 and newer, the editor uses Flutter’s per-corner display radii in logical pixels when available. Only the outside ends of the header and dock follow the display curve. The layout targets 3 logical pixels of clearance and moves controls inward only if rounding alone cannot fit. Gallery actions, the end of the grid and floating editor panels also account for the curve. The paper stays edge to edge. On iPhones with a home indicator, the safe insets provide a conservative estimate. The physical radii stay with the paper while rotated overlays remap them with the cutouts.

With Layers open, drag or pinch outside the panel to pan, zoom and rotate without painting. Tap outside to dismiss Layers.

Choose **Canvas actions → Actual pixels (100%)** to center the drawing at one physical screen pixel per drawing pixel. This snaps the page to its saved quarter-turn and aligns the artwork with the physical pixel grid. The document size stays unchanged.

A quick two-finger pinch inward fits the canvas on release wherever a pinch controls the canvas, including on exposed paper behind Colors, Layers and other panels. Fit uses the full viewport beneath the floating controls, preserving the drawing’s aspect ratio without an extra border. Close the span by at least half and at least 64 logical pixels within 220 milliseconds. Lift within 60 milliseconds of the tightest point. A slower pinch, a pause, or reversing direction keeps manual zoom. The Fit command uses the same 220 ms eased return to center, scale and the saved page orientation. New input interrupts the transition.

The previous-tool pen shortcut and brush shelf wait for a floating image move to finish before changing the drawing tool. If the source image cannot be rendered, the selection stays active for retry or cancellation.

### Shared pen hover

Moving the pen above the sheet updates an independent cursor overlay. The
outline uses a dark outer stroke and a light inner stroke at fixed display-pixel
widths. Leaving the paper or lowering the pen clears it. Selection, Lasso fill
and navigation-only modes suppress the brush cursor.

Android reports pen exit directly to the editor. Moving over a control,
opening a dialog or losing window focus also clears the outline. If the driver
stops reporting hover without an exit, the outline expires after 1.2 seconds
of silence and returns on the next hover movement.

Android forwards the latest pen hover position once per display frame.
Touch takes priority across the editor, dialogs and gallery. A touch discards
any queued pen movement. While a finger operates a control, the outline can
resize in place. The next hover movement after the last finger lifts resumes
tracking. Canvas navigation hides the outline. Pen contact, exit and button
changes still go through immediately. A pen leaving the size or opacity rail
clears its hint without interrupting an active finger adjustment.

For missed touches, see the [Android input check](TESTING.md#android-pen-and-touch).

Some tablets suppress finger touches before the app receives them. In
**Gestures and pen**, assign **Next pinned tip** to one pen button and
**Show / hide tip sliders** to the other. With the sliders open, the Android
volume keys adjust Size while the pen is in range. Existing button assignments
stay unchanged until you choose new ones.

During a Smudge drag, the shared editor uses the most recent position, pressure
and bearing received for the next display frame. The brush still interpolates
between those positions in document space. Lifting the pen applies the release
position before committing the stroke. Cancellation drops the queued sample and
restores the original pixels.

For large tips the hover outline keeps the actual on-screen brush diameter.
A two-tone center dot stays under the pen when the circumference extends beyond
the sheet or the visible canvas. Zooming preserves the outline's display width.

On the Xiaomi Pad 6 at 63% fitted zoom, Android stylus hover events on the
same spot produced a visible Jetpack Round circumference at 515, 516 and
517 canvas pixels. Screenshot comparisons with the pen over another spot
measured mean edge contrast changes of 109, 120 and 118 grayscale levels
out of 255 at the strongest sampled radius.

Tap a dock preview to select its default. Tap the active preview again to open the group. Swipe horizontally through six slots per page. Each group remembers its page for the current drawing session. Switching groups moves the picker to the new slot. Selecting a tip updates that group’s default and dock preview without closing the picker. The chevron opens the searchable library.

In the expanded Tip library, tap the folder for **Manage tips**, importing tips and packs, and exporting the active group. The selected tip’s name heads its own actions. **Manage tips → Groups for active tip** changes membership without moving the tip out of its other groups. You can also favorite, duplicate, share, export or test the tip, and edit custom tips in Tip Studio. **Other library tools** temporarily opens the older library for tools still being moved.

In Search, use **Filter tips** to see Favorites, Custom or Experimental tips. A tip in several groups appears once, with the current group taking priority when it matches. Close search to return to the same group layout. Pixel previews in the picker use the current pixel size and opacity.

In the expanded Tip library, tap the pin icon for **Toolbar pins**. Turn off **Individual shortcuts** to hide the extra slots from older builds. Check the groups you want, or start with **Unpin all** and pick a few. Tap **Apply** to save or **Cancel** to discard changes. Unpinned groups remain in the library. With no pins the current tip still opens the picker.

Tap the same dock preview or tap outside with one finger to close the picker. A dismissal tap on the paper leaves no mark. Pen input, dragging, pinching and rotating keep the picker open.

Screen readers announce the current tip as a Brushes button with the tip name and each pinned tip as a separate button. Tap Eraser to erase, then tap it again to choose an eraser tip. **Tools → Stroke eraser** removes whole recent marks on the active layer and frame. Sweep to remove several in one undo step. Choose a regular eraser for flattened pixels or photos. Tools opens the drawing tools tray, including Smudge. A configured stylus shortcut opens the same tray.

Tap any drawing tip to return to Draw, including the tip used before switching tools. Only Draw highlights a tip. Tap the highlighted tip again to open its group. Smudge, Color push, Blur and Pixelate keep their own settings. Bucket fill stays active for repeated taps until cancelled or another tool is chosen. Dragging a color still fills once.

Choosing ink from the palette, color picker or eyedropper while erasing returns to the last tool that uses ink (Draw, Lasso fill or Bucket fill). Closing the picker without choosing a color leaves the eraser active.

Hold the current tip to open the rail. **Adjust tip** sits between Size and Opacity. Size changes affect the next samples of a wet stroke. Android volume keys also step through sizes while the rail is open and the pen is hovering or drawing. The non-alphabetic Xiaomi Smart Pen Keyboard sends Page Up and Page Down for its two buttons.

Eraser hover shows only the size outline, including when the pen pauses after lift. The erase sample belongs to explicit tip adjustment.

Size sits above opacity in a vertical rail up to 56 logical pixels wide. During adjustment or hover, the canvas tip preview shows the active size or percentage at a fixed position just below the preview center. The rounded digits use the inverse RGB of the selected ink at full opacity, with a contrasting shadow. Both tracks stay visible when the rail has room. In tighter layouts, **Adjust tip** opens the same stacked tracks against the edge.

The preview renders a fresh dab at the selected size and current canvas zoom. For screentones such as Manga dots, size changes the painted area while the pattern keeps its spacing in canvas pixels.

Layers docks at the right edge on a transparent backdrop. In portrait it uses at most 55% of the safe height so the rest of the sheet remains visible. Layer drag labels stay inside the palette.

Holding a layer over a valid destination previews its stacking order on the live canvas. Leaving the list or canceling restores the original order. Dropping commits one undoable change.

The color picker leaves the surrounding artwork at its actual brightness. On-canvas filter adjustments open at the right edge, and tablet selection placement leaves room for the artwork beside its confirmation controls.

### Painting with a linked color

Open Colors, pick a starting color and tap **New linked color layer**. Enter a name such as **Face** or **Jacket lining**, then tap **Create layer**. Layers shows the name and a color dot even on blank cels. To rename it later, select its row in Layers and edit the name. Paint on that layer on any animation frame. To change it later, select the layer, open Colors, choose a replacement and tap **Recolor all frames**. Undo restores the previous color across the sequence. Each linked layer has its own color, and ordinary layers can contain any number of independent colors.

The shared editor uses translucent charcoal control surfaces so artwork shows through the space between buttons. Color swatches and artwork previews retain their own colors. Tapping the canvas outside Colors accepts the selected color when the hex entry is valid. Cancel color change or Escape discards the draft. Previous color restores the opening color while editing and recalls the previous picker session’s starting color on reopening.

### Brush tip dock

Tap a stroke sample to select that tip. Its name appears for 900 ms. Without
pen hover, the canvas also shows a temporary dab at the current zoom with
its size and opacity. Touch the canvas to dismiss it and start drawing
immediately. The preview leaves the artwork and undo history unchanged.
Hold a sample to select it and show Size and Opacity
side by side along the length of the dock. Drag either slider, or continue the
original hold into a slider and release. The dock sample briefly shows the
adjusted size or opacity, and the canvas shows the tip footprint. Hold the
same sample again or tap the workspace outside the paper to close the
sliders. Drawing a stroke or dot keeps them open. The tip strip scrolls
independently of the fixed Eraser, Select and Tools buttons.

Hold **Eraser** to select it and show the same sliders for its tip. The
Eraser button shows the current value while you adjust it. Tap the active
Eraser to choose a different eraser tip. Eraser picker samples use white on dark.
Adjusting eraser size or opacity previews a temporary cut through the selected
editable layers, including the paper or paint underneath. A stylus shows its
outline as it moves and the same cut after 120 ms at rest. The preview never
changes saved pixels or undo history.

### Arranging items

In Drawings, choose **Reorder** to drag several cards into order. A checkmark saves the draft and X or Back cancels it. While arranging, a center drop reorders cards. Outside this mode, hold a drawing and drop it on another to create a stack. Movable items gently rock unless the device requests reduced motion.

In Page options, **Arrange pages** makes the existing thumbnails wiggle in place. Drag one onto another slot, then tap X to discard the changes or the checkmark to save them. Confirming keeps the current sheet open and records one undoable page operation.

Use **Arrange clips** or **Arrange overlays** to drag items within their track. Saving keeps the selected clip active and preserves overlay start times. Hold a frame chip and drag it to the insertion line to reorder frames directly.

Arrange mode stays inside the current panel for layers, video clips, overlays, tip categories and drawing tips. Use the handles to move items, then confirm or cancel.

**Arrange layers** moves groups intact and applies the whole order in one undo step. Drag a single layer directly in Layers to reorder it within a group or change its membership.

## Organizing and exchanging drawings

In Gallery options, use **Sort and group** to choose a field, direction and optional category headings. Grouping keeps stacks intact in a separate section. Inside a stack, the same choices apply to its drawings. Use Manual order to restore the saved layout. Reorder starts at the displayed order, including when sorted. Cancel discards the draft. Confirming a reorder saves it as manual order. Drag within a category while grouping is active. Opening a stack spreads its cards from the cover, unless reduced motion is enabled.

Resolution means pixel area. Aspect ratio uses the displayed page orientation. File size counts local project files including media and history. Duration uses the clip sequence or animation timing. Layer and color comparisons use the current page. Color starts at red and follows the hue wheel using a chroma-weighted thumbnail histogram. Neutral drawings come last in that direction.

Drop local files from another app into Drawings to import independent copies. An image becomes a drawing, while GIFs and videos create media projects. On the canvas, dropping an image adds a photo layer and dropping a GIF or video appends a clip. Drop .tipbrush and .tipbrushpack files in either place to add tips. Drop .tipstroke projects in Drawings.

For an outgoing copy, choose **Select drawings**, hold a drawing and drag it to an app that accepts files. Each drag exports the held drawing. **Settings → Drag out as** defaults to PNG. JPEG, editable TipStroke, animated GIF and MP4 are available. Motion formats require animation or media. Receiving apps and operating systems control which drops they accept.

Hold a drawing in the gallery or inside a stack and release in place to select it. Drag after holding to move or stack it. In selection mode, Duplicate and Move to Trash appear beside Select All and Export when the toolbar has room. On narrow screens or with larger text, open **Selection actions** for both commands. Moving drawings to Trash still asks for confirmation.

In **Select drawings**, start a horizontal swipe on a card, then sweep across rows. The first card sets whether to select or clear the range. Backtrack to shrink it. Start vertically to scroll, or hold still on a drawing to drag a file out.

Swipe down on a fitted drawing preview to shrink it into its gallery card. A short pull springs back. When zoomed in, one finger pans the drawing.

To take a drawing out of a stack, hold its card, hover over the back arrow until the gallery opens, then drop on an edge, an empty area or another stack. Cancelling leaves the drawing in its original stack.

### Combining hand animation and footage

The first video or GIF added to an animation starts at the selected drawing's start. To keep the entire last drawing visible before the movie, add a blank frame first or slide the movie later. Further sequence clips append in order.

Pause and expand the timeline. Scrub to a clip and drag its center to change when it starts. Moving a sequence clip moves the following sequence with it and leaves the drawings at their original times. Clips stay in order. In Video clips and keyframes, pick a clip directly to adjust a separate overlay.

Drag either end of a movie or GIF to trim with a live preview. Pause during a drag for 450 ms to switch to fine steps (10 logical pixels per step). Release to save as one undoable change. Use Append drawing after media beside the strip to continue animating after the last clip. Repeat for more drawings or adjust Hold to extend a drawing.

In Sort and group, tap the arrow beside the sort field to reverse the order. Hover or hold to read the current direction.

On a phone, turn sideways to move the animation timeline to the long edge between the toolbars. The compact landscape view pairs the frames with the scrubber. Expand it for editing. With video, the upper row combines playback controls and seeking, while clip handles and drawing frames share the lower row.

In Settings → Gestures and pen, **One-stroke eraser** defaults off. Turn it on to restore the previous tip or tool after one completed erase, including an image mask stroke. Navigation taps still follow the separate empty-erase preference.

In Settings → Gestures and pen, Return after an empty erase defaults on. An accepted eraser stroke with no committed edit restores the tool from before entering the eraser, even after changing eraser tips. Tapping the empty margin also returns to the previous tool. With finger drawing set to navigation or a drag shortcut, a single tap on blank paper returns without making a stroke. Canceled input, pans, pinches and temporary stylus tools do not trigger this switch.

Most used ranks available tips by completed strokes across projects. Drawing and erasing have separate rankings. The private studio-activity.json file holds local yearly counts by stable tip ID and tool. Each accepted edit counts once even if later undone. Empty strokes, hovering and browsing do not count.
Recent lists the last 12 distinct tips in stroke order. Tap any ranked tip to use it.

**Active time** appears centered between Close and Export only while drawing progress replay controls are visible. It ignores taps and shows editing time separately from playback length. The counter shows minutes and seconds, then hours and minutes. It starts on canvas or tool input. It pauses after two minutes without input, while the app is inactive, while a modal route covers the editor, during replay or timeline playback, and on exit. Resume requires another interaction. The counter measures editing sessions including short thinking pauses. It does not estimate work done before tracking started.

Drawing info can show **Active time** on gallery cards. Each local project keeps its own versioned active-time.json beside the artwork, shared across book pages. Each bucket holds elapsed milliseconds for the local calendar year when work happened. A monotonic clock measures elapsed time. The app atomically checkpoints active sessions every 30 seconds and on pause, separately from artwork, progress and undo. A crash may lose the last interval. Copies and portable imports start fresh. Moving to the vault or trash preserves the file but removes the project from review. Permanent deletion removes the file.

Gallery options → Year in review reports active time and the drawing with the most tracked time for that year across current gallery projects, including older drawings. It also builds a chronological mosaic from current gallery previews and the same creation dates as gallery sorting. It excludes trash and vault artwork. Choose a year and swipe to Tools for that year’s local totals.

Sharing counts successful share-sheet target selections for artwork exports on hosts that report them. A batch counts once. These numbers cannot verify delivery. Tip exports, dismissals and unavailable results are excluded. Only the reported destination app is recorded, without a prompt. Forget recipient names removes previously entered labels while retaining app counts. No contacts or message contents are read.

### Quick crop

Choose **From image** for a new drawing or **Import image** in Layers. Leave the handles alone to keep the original file bytes, or drag an edge or corner and move the selection by dragging inside. **Reset** restores the whole frame. **Next** previews the new drawing resolution using the selected dimensions. In Layers, **Import** fits the selection to the drawing. A partial selection becomes a lossless PNG of the first frame in the editable photo layer. The source file stays unchanged.
