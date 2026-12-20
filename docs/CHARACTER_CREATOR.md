# Character creator and music video

**Priority** · Next major creative workflow alongside [editable strokes](EDITABLE_STROKES.md). **Status** · First layer-based character creator available in the shared editor.

## Using the creator

1. Open **Canvas actions → Character creator → New character**. Assign an existing paint layer as the head or start a new one.
2. Tap **+** beside Eyes, Mouth, Hair, Torso or Outfit. Name a choice and draw on a new layer or assign an existing one. Draw the artwork where it belongs. Add a custom slot for other parts.
3. Tap a choice to switch it on, or **None** to hide that slot. Give several layers the same slot and choice name to switch them together. Use Layers to stack a coat behind the torso and its collar in front. Tap the three dots beside the slot to show each layer’s thumbnail, drawing and detach controls in place. Position all choices together or tap the checkmark to return to the choices.
4. **Pose head** moves Head, Eyes, Mouth and Hair. **Pose body** moves Torso and Outfit. **Pose all** includes custom slots. These use the regular Transform tool. Hidden choices move with the visible ones. Each pose or switch is one undo step.
5. Copy a character and use **Pose all** to move the copy away from the original. The copy has independent choices and edits. The character picker follows the active part when reopened.

[CharacterEditor](../lib/character.dart) stores an optional character, slot and choice name triple in layer metadata. Layer visibility and stack order remain authoritative. Names are local to the drawing. Existing layers count toward the normal 64-layer limit. Copies share committed raster buffers until edited and omit layer groups. Remove clips and references before copying. The [panel](../lib/character_panel.dart) uses the editor thumbnail cache. Posing uses current-frame raster transforms, including resampling and canvas clipping. Choice visibility applies across the timeline.

[Regression tests](../test/character_test.dart) cover two characters, a rotated and scaled copy, an eye swap, a two-layer outfit, undo, redo, save and reopen. Check on a phone with actual line art next. The next design step is reusable source art with editable pivots, independent instance transforms and explicit propagation of art changes. Repeated raster transforms can soften the current artwork.

## C1 target and remaining design

Build a small, in-memory character on the main canvas. Draw a head, two eye sets, two mouth shapes and two shirts. Pick the head and choose **Eyes → Closed**. The eyes should blink in place. Swap the shirt while the character is tilted and scaled. Undo the outfit change and keep the blink. Do this with original test art, without manually realigning anything or duplicating the whole character.

- Give each character a named collection of parts. An eye picker shows only that character’s eye options by default. Allow an artist to add an existing drawing, draw a new option or deliberately share a part across characters.
- Store the attachment point and stacking order on the slot. Each art variant has a matching pivot and optional fit adjustment. Put eyes and mouth under head, clothing under torso. Moving a parent moves its children. Include an empty choice and support outfits consisting of several parts behind and in front of the body.
- Separate a reusable character definition from each placed instance. Keep the chosen variant IDs, pose and transform on the instance. Test two instances wearing different outfits and replacing one source asset without losing either pose.
- Use the existing canvas, selection, history and timeline. Render only visible choices. Share source art, bound decoded textures and avoid allocating character resources in ordinary drawings.

## Milestones

| Stage | Artist outcome | Proof |
| --- | --- | --- |
| C1 · Layer workflow implemented, pivots pending | Swap parts in place and undo on the canvas | Run the head, eyes, mouth and shirt demo above with two instances. Inspect seams, pivots, clipping and layering at high zoom. |
| C2 · Library | Save a character, expression and outfit, then reuse them in another project | Round-trip stable IDs, pivots and original art through local save and portable project export. Handle missing parts and edits to shared assets explicitly. |
| C3 · Performance | Animate one character over a recorded shot | Keyframe position, rotation and scale. Hold each expression or mouth choice until the next key. Scrub in either direction and reopen on the same frame. |
| C4 · Posing | Pose articulated limbs, pin a hand or foot, and reuse actions | Start with parented joints, limits and pose presets. Check deformation and inverse kinematics against hand-keyed poses before expanding. |
| C5 · Games | Export consistent sprites, poses and animations | Test transparent PNG sheets with constant origins, pivots, frame durations and attachment metadata in a game project. Preserve independent parts for runtime swapping. |
| C6 · VTubing | Perform with a reusable avatar | Start with hotkeys for expressions, blinks and mouth shapes, then optional local audio-driven lip sync and face tracking. Validate latency and transparent output before choosing runtime formats. |

## Music-video acceptance shot

Use an artist-supplied character and a short recorded clip with a clear beat. The character enters, lands on the beat, changes expression, moves behind a foreground object and exits. The exported shot should match the preview with the music intact.

1. Audit clip import, timeline scrubbing, existing transform keys and MP4 export on Android and iOS. The [existing video workflow](ROADMAP.md#single-track-video-edits-android) has silent export. First prove source audio passthrough on an uncut clip and test an independent music track with an offset.
2. Place a character instance over the clip, add beat markers and key pose and part changes. Define whether each overlay follows the clip or the song when trimming. Verify timing after split, seek, save and reopen.
3. Add manual foreground masks and contact shadows. Try motion tracking with manual correction after a hand-keyed shot works.
4. Compare preview and export frame by frame at entry, impact and exit. Check source timestamps, audio drift at the beginning and end of a full song, export time, RAM and thermal behavior on the S25. Test variable frame rate footage and share the reopened project between devices.

Update this page and the [work board](WORK_BOARD.md) with the next demo, implementation references, measured results and blockers after each session.
