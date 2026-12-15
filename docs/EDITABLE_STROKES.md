# Editable strokes

**Current stage** · M1 and M2 implemented on `unstable`, device validation pending. **Next task** · Compare last-stroke drawing and edit latency on the S25 before deciding on M3.

## Where to resume

Draw a pressure-sensitive Bubbles S-curve over ink. Open **Canvas actions → Edit last stroke**, adjust width and light direction, then Cancel. Repeat and Apply. Check Undo, Redo and a second edit of the same gesture. Try recoloring a pencil without changing the active tip. Compare p95 CPU paint and missed frames with capture enabled and disabled on the same Android release device. Measure preview latency, peak RAM and retained memory after a long drawing and after closing. Inspect the largest available custom stamp and sharp turns.

The [replay code](../flutter_lab/lib/last_stroke.dart) keeps one gesture per enabled sketch in RAM. The [panel](../flutter_lab/lib/last_stroke_panel.dart) previews width, color, opacity and glass lighting. The drawing remains raster on disk. A new committed paint edit, Undo, Redo or reopening ends editability. Changing the active brush preserves it. Keep the [character creator](CHARACTER_CREATOR.md) moving alongside this work. C1 can start before M3.

## Milestones

| Stage | What the artist can do | Evidence to record |
| --- | --- | --- |
| M1 · Tested | Reproduce the same stroke from its saved gesture in memory | Pixel comparisons for a tap, variable pressure, tight turns, and a tile boundary. Include a stroke over existing paint. |
| M2 · Device check | Change the last bubble’s width and light direction after pen lift on the shared canvas | Before and after samples. Cancel restores the original exactly. Undo and redo treat one adjustment as one edit. Check that the underlying sketch stays intact. |
| M3 · Proposed | Close the app, reopen the drawing and edit that bubble again | Versioned project round trip, recovery and export checks. Verify that old drawings still open and that changing a preset cannot silently change existing art. |
| M4 · Proposed | Select an older stroke under newer marks and adjust it | Compare the result against full replay. Measure memory, input and edit latency on dense drawings. Limit redraw to affected tiles. |
| M5 · Proposed | Use the same gesture with another material | Choose the second brush from real drawing feedback. Compare pressure response, distinctive use and sustained performance before expanding the system. |

**Why Bubbles first?** A tap tests the tip. A curve tests pressure and joins. Moving the reflection tests whether geometry and appearance can change independently. These cases reveal problems quickly, even in a tiny drawing.

## Decisions and boundaries

- One shared editor and Tip Studio. Reuse the current camera, input, history conventions and export paths where possible.
- A Bubbles gesture starts as a round drop and stretches along an open path. The artist controls width with pressure. The separate Bubble outline style remains available to custom tips.
- Keep experiments in Experimental. A factory brush needs a distinct purpose, predictable feel and [device checks](BRUSH_ENGINE.md#release-checks-for-a-default-brush). The artist chooses which similar tips to keep visible.
- Keep raster painting fast. Avoid full-canvas snapshots per stroke, unbounded history and background changes to existing art. Decide how to store editable marks alongside raster layers after the replay and editing tests.
- Later ideas include editable graphite, raised paint with adjustable lighting, flowing water and poseable characters. Mixed SVG and raster layers are a separate open design question.

## Capture and edit limits

- Ordinary pen, library and pencil strokes on visible, unlocked paint layers qualify. Skip pixel tools, selections, paint-inside, mirroring, reference setups, linked color, alpha locks and live or reveal recording. Check that the gesture still belongs to the active layer and frame before publishing.
- Reuse the pre-stroke tile references from history. Limit capture to 8,192 accepted input samples and 256 affected tiles. Preview in isolated copy-on-write tiles, yield between samples and publish complete previews through the existing unfinished-stroke transaction. A single expensive dab can still block a frame. Cancel restores committed tiles and autosave ignores previews. Apply creates one undo step.
- The in-app brush probe includes capture. Compare the same settings, size and zoom before drawing performance conclusions. Decide whether persisted editing is useful enough to justify storing gestures, brush snapshots and underlying pixels. Consider an opt-in editable layer before changing ordinary files.

## Evidence and open issues

| Source | Observation | Follow-up |
| --- | --- | --- |
| S25 Android release, factory settings before `b68e59f7` | Jetpack Soft at 96 px was the only preset over the smooth CPU budget, at 9.55 ms p95. The previous Bubbles at 44 px measured 5.73 ms. | Check sustained strokes and stylus feel on the updated build. |
| Local Flutter benchmark at `b68e59f7` | New Bubbles at 44 px measured 2.24 ms CPU p95, median of five runs. Tight bends can show a crease in the reflection. | Inspect slow curves and fast reversals over light and dark paint. Keep phone and desktop measurements separate. |

## Progress log

- [M1 and M2 tests](../flutter_lab/test/last_stroke_test.dart) · Exact replay for a tap and pressure curve crossing tiles over existing ink, changed live settings, and visible non-pixel library presets at 1.75×. Verified relighting, cancel, autosave isolation, consecutive edits, undo and redo. [Editor test](../flutter_lab/test/editor_chrome_test.dart) exercises stylus input through Apply. Reviewed the floating panel on dark and light artwork at 360, 684 and 820 logical pixels wide, including enlarged text. Physical-device performance is still open.

- `b68e59f7` · Shared drawing surface for SVG and paint, on-device brush sorting and hiding, continuous laser trail, and experimental Soap bubble tip. Committed bubble strokes are still raster pixels. The editable stroke milestones above are open.

For each session, update the current stage and next task at the top. Add the change, commit or file reference, evidence, remaining concerns and any decision that changed. Keep the [work board](WORK_BOARD.md) as the project-wide index.
