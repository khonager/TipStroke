# Editable strokes

**Current stage** · Planning on `unstable` · **Next task** · M1, replay one Bubbles gesture

The first demo should let an artist draw a bubble over a sketch, lift the pen, make the bubble wider, and slide its reflection to the opposite side. The original pressure changes and the sketch beneath it should survive every edit.

## Where to resume

Start with **M1**. Capture a tap, a pressure ramp and a tight S-curve in document coordinates. Replay each through the existing soap bubble painter in a Flutter test. Compare the committed pixels to drawing the same samples directly. Change the current brush and color before replay to catch accidental dependencies on live settings.

The timeline already captures position, pressure, tilt, direction, time and speed in [sketch_timeline.dart](../flutter_lab/lib/sketch_timeline.dart). Investigate reusing that sample format. Keep the gesture and its brush settings independent of the current brush library. See [bubble_tip.dart](../flutter_lab/lib/bubble_tip.dart) and [bubble_tip_test.dart](../flutter_lab/test/bubble_tip_test.dart). Record the test result and the next open question here before moving on.

## Milestones

| Stage | What the artist can do | Evidence to record |
| --- | --- | --- |
| M1 · Next | Reproduce the same stroke from its saved gesture in memory | Pixel comparisons for a tap, variable pressure, tight turns, and a tile boundary. Include a stroke over existing paint. |
| M2 · Planned | Change the last bubble’s width and light direction after pen lift on the shared canvas | Before and after samples. Cancel restores the original exactly. Undo and redo treat one adjustment as one edit. Check that the underlying sketch stays intact. |
| M3 · Planned | Close the app, reopen the drawing and edit that bubble again | Versioned project round trip, recovery and export checks. Verify that old drawings still open and that changing a preset cannot silently change existing art. |
| M4 · Planned | Select an older stroke under newer marks and adjust it | Compare the result against full replay. Measure memory, input and edit latency on dense drawings. Limit redraw to affected tiles. |
| M5 · Proposed | Use the same gesture with another material | Choose the second brush from real drawing feedback. Compare pressure response, distinctive use and sustained performance before expanding the system. |

**Why Bubbles first?** A tap tests the tip. A curve tests pressure and joins. Moving the reflection tests whether geometry and appearance can change independently. These cases reveal problems quickly, even in a tiny drawing.

## Decisions and boundaries

- One shared editor and Tip Studio. Reuse the current camera, input, history conventions and export paths where possible.
- A Bubbles gesture starts as a round drop and stretches along an open path. The artist controls width with pressure. The separate Bubble outline style remains available to custom tips.
- Keep experiments in Experimental. A factory brush needs a distinct purpose, predictable feel and [device checks](BRUSH_ENGINE.md#release-checks-for-a-default-brush). The artist chooses which similar tips to keep visible.
- Keep raster painting fast. Avoid full-canvas snapshots per stroke, unbounded history and background changes to existing art. Decide how to store editable marks alongside raster layers after the replay and editing tests.
- Later ideas include editable graphite, raised paint with adjustable lighting, flowing water and poseable characters. Mixed SVG and raster layers are a separate open design question.

## Evidence and open issues

| Source | Observation | Follow-up |
| --- | --- | --- |
| S25 Android release, factory settings before `b68e59f7` | Jetpack Soft at 96 px was the only preset over the smooth CPU budget, at 9.55 ms p95. The previous Bubbles at 44 px measured 5.73 ms. | Check sustained strokes and stylus feel on the updated build. |
| Local Flutter benchmark at `b68e59f7` | New Bubbles at 44 px measured 2.24 ms CPU p95, median of five runs. Tight bends can show a crease in the reflection. | Inspect slow curves and fast reversals over light and dark paint. Keep phone and desktop measurements separate. |

## Progress log

- `b68e59f7` · Shared drawing surface for SVG and paint, on-device brush sorting and hiding, continuous laser trail, and experimental Soap bubble tip. Committed bubble strokes are still raster pixels. The editable stroke milestones above are open.

For each session, update the current stage and next task at the top. Add the change, commit or file reference, evidence, remaining concerns and any decision that changed. Keep the [work board](WORK_BOARD.md) as the project-wide index.
