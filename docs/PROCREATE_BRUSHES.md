# Importing Procreate brushes

Open the expanded **Tip Library → Manage library → Import tip or pack**.
Choose a local `.brush`, `.brushset` or `.zip` containing them, check the source counts and choose
**Import**. Cancel leaves the shelf unchanged. A set uses the filename as its
group and follows ZIP directory order. Reimporting creates independent copies.
Use **Edit tip** in the folder menu to tune Shape & grain and see examples of
unmapped keys in Description. Export the result as a TipStroke tip or pack.
Keep your source file. The importer leaves it untouched and does not embed it
in shared tips. Only import and share artwork you have permission to use.

## Evidence and limits

This is an experimental translation. A private ZIP of 41 exports produced 41
editable tips on phone and tablet layouts. Six were combined brushes. Just one
had embedded shape and grain pixels. The remaining references need source
images from the artist to restore those textures. All 41 test strokes were
nonempty and distinct and matched their TipStroke round trips. No matching
Procreate render has been measured. Only synthetic data is checked in.

Public references include the
[decoder field schema](https://github.com/aumlette-lab/procreate-brush-decoder/blob/procreate-brush-decoder/src/data/procreate-brush-decoder-v1.7.json),
[archive layout and bundled source handling](https://github.com/tohsakarat/Brush-Converter/blob/main/brushset-parser.py)
and [white-on-black source convention](https://sandyseacastle.github.io/brush-converters/tools/krita-to-procreate/).
These community observations do not specify Procreate's renderer.

| Feature | Translation | Fidelity boundary |
| --- | --- | --- |
| Single and set | Binary NSKeyedArchiver root in Brush.archive, sibling Shape.png and Grain.png or uniquely role-labelled PNGs ending in -Shape, _Shape, -Grain or _Grain. Skip Reset, AppleDouble and __MACOSX. Sub01 and similar secondary tips are reported and omitted | One ZIP wrapper may contain brushes or sets in folders. No deeper archives, XML plists, manifest ordering or combined brush composition |
| Masks | White luminance times alpha, fitted to 256 px square. Edit, invert or replace in Studio | No thumbnails or bundled assets. Absent shape becomes round, absent grain becomes none. Resampling and polarity need comparison |
| Size and spacing | Start at 32 px, plotSpacing as diameter fraction, limited to .001–2 | Match diameter manually. UI percentages and size limits are uncalibrated |
| Pressure | Positive size response sets minimum width. Positive opacity and flow responses combine into minimum opacity. Fit up to six dictionary or string points per curve in log space. Compose the overall response with size and an amplitude-weighted combination of opacity and flow exponents. Studio limits both exponents to .25–2 | No inverse response, independent flow curve, spline or Pencil calibration. Unknown curve forms use linear |
| Shape | Angle from radians, roundness as aspect, full positive rotation follows bearing. Normalized count ×16, limited to 1–8 | No partial rotation, flip, azimuth, barrel roll or count jitter |
| Jitter and scatter | Larger path jitter becomes radial scatter, shape scatter becomes angular jitter up to 180°. Size and opacity jitter use seeded dabs | Different distributions, no spacing jitter or shared random seed |
| Motion | Larger of smoothing and moving average sets stabilization. Negative speed size maps to taper. Tilt size expands the stamp | No FFT filtering, tilt thresholds, gradation or tilt opacity |
| Grain | Depth and estimated repeat period of 64 × √scale px. Texturized uses canvas. Moving uses stamp at zero movement, otherwise Follow path | No continuous slip, rotation, zoom, depth modulation, contrast or blend modes |
| Paint | Maximum opacity and glazed flow, normal compositing | No wet mixing, edge effects, color dynamics, special blend modes or dual tips |

The converter creates validated version 2 stamp packages. The shared renderer
and existing packages are unchanged. Matching wet mixing, continuous grain
motion and arbitrary curves would require new rendering and Studio controls.
First measure a reference that isolates each difference.

ZIP and plist processing runs in an isolate. Read only stored or deflated
entries in memory. Reject unsafe paths, duplicates, encryption on used entries,
bad checksums and inconsistent inflated sizes. Limits are 32 MiB input, 4096
entries, 200 brushes, 64 MiB total selected data including inner archives, 1 MiB per settings file
(8 MiB total), 16 MiB per PNG, 4096 px per side and 128 Mi pixels in aggregate.
Bound plist references, nesting and strings. Decode validated PNG headers
sequentially through Flutter. A malformed selected source fails the conversion
before shelf installation. Split large sets in Procreate.

## Reproducing comparisons

1. Rebuild the self-authored fixtures with
   `python3 test/fixtures/procreate/generate.py`. Run
   `./tipstroke test test/procreate_import_test.dart test/export_destination_test.dart`.
   The deterministic 220 × 128 test uses a 32 px tip from (20,64) to (200,64)
   in 1 px steps, pressure .25 to 1, tilt .45 radians after pen-down, ink
   #994422. It checks pixels across a tile boundary after exchange and Reset,
   and verifies the shape and grain each change the result.
2. For calibration, supply one self-authored .brush with embedded sources
   and its unscaled, transparent sRGB RGBA PNG. Record Procreate version,
   canvas dimensions, brush size, opacity, ink and device pressure settings.
   Use an upright, full-pressure tap first. On a 1024 × 1024 canvas place it at
   (128,128), then draw from x=128 to 896 at y=320 with steady pressure,
   y=512 with a light-to-heavy ramp and y=704 with tilt. Cross the last line
   vertically at x=512 with a second pass. Keep each stroke about two seconds.
3. Match tap diameter and pen settings in TipStroke. Export the same canvas
   without background, scaling, alignment changes or color conversion.
   With Pillow installed, run
   `python3 tools/compare-brush-strokes.py procreate.png tipstroke.png`.
   Record bounds, alpha mass ratio and mean/max absolute premultiplied RGBA
   errors over the nontransparent union. Check a blank candidate and a
   self-comparison as controls. Inspect stamp gaps, grain phase and crossings.
4. Repeat random or hand-drawn trials at least five times per app and compare
   variation within each app before attributing differences to conversion.
   Hand-drawn motion is approximate. Claim exact parity only for identical
   input samples and settings with zero channel errors on every tested pixel.
   Verify OS picking and reopening on Android and iPad separately.
