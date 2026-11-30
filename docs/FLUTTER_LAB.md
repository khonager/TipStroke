# Flutter drawing lab

The experimental Android release includes the production editor and a Flutter activity accessible from the gallery. Both use the normal TipStroke package and signing identity. Lab changes stay on the experiment branch. The lab keeps a separate local sketch and can reopen the single-layer format from the earlier lab. On iOS the same Dart editor currently runs in a standalone simulator host.

## Comparing input on a tablet

1. Open the lab, select Pen, and use Direct round. Draw quick corners, small circles and abrupt stops. Repeat with Stabilized round using the same size, zoom, and speed. The fixed-width tip controls for nib shape and pressure when comparing smoothing.
2. In the regular editor use Jetpack Round on a normal paint layer with Elastic line off. The native preview can use Android input prediction. Compare the distance from the nib to visible ink in motion and whether the stroke ends where you stopped. Slow-motion video with the pen and screen in the same shot can measure physical delay.
3. In the lab choose Tilt shader. Hold pressure steady, shade upright, lower the pen toward the glass, then rotate the barrel's leaning direction. Watch the reported angle and mark width. On Android the regular editor's Pencil has a shading transition around 45 degrees. More canvas actions → Diagnostics displays its raw tilt in radians.
4. Increase canvas size in the lab's **Canvas and layers** menu. Try more visible layers with marks on each one, a wide brush, repeated undo/redo, and a close/reopen. A large empty canvas uses very little tile memory. A large covered canvas, compositing multiple painted layers, and undoing a broad edit exercise different limits.

## Growing the shared editor

The existing Android gallery can host an entire Flutter editor while native projects remain available. Each new slice can be compared in the same installation. A shared scene with recorded input can check pixels, layer state, undo/redo and save/reopen behavior. Physical pen measurements cover the input and presentation work around the shared engine.

Before opening an existing native project in the lab, port its reader and validate drawing, masks, layers and round trips on copies. Separate autosaves let the current editor keep opening the originals during the experiment. For a single iOS app, the native gallery would also need to present an embedded Flutter view controller. The current iOS simulator target validates only the standalone host.
