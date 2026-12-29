# Importing Procreate brushes

## Dry glaze load

For explicitly non-recursive glazes with zero dilution, wetness variation, attack, grade and falloff, saved load no longer implies a distance fade. This is an inferred mapping. Native dry Charge zero means sustained paint. On shelf restore, earlier imports with diagnostics, matching dry defaults and unchanged Charge upgrade once. Saved strokes and standalone native files retain their recorded values. Older shelves without diagnostics need reimport or manual Charge zero with wet paint disabled. Old tips lack the original falloff field. Explicit vendor falloff is still not calibrated.

Open the expanded **Tip Library → Manage library → Import tip or pack**.
Choose a local `.brush`, `.brushset` or `.zip` containing them, check the source counts and choose
**Import**. Cancel leaves the shelf unchanged. A set uses the filename as its
group and follows ZIP directory order. Reimporting creates independent copies.
Use **Edit tip** in the folder menu to tune Shape & grain and see examples of
unmapped keys in Description. Export the result as a TipStroke tip or pack.
Open **Tip Studio → Source images** to check the original shape and grain
filenames. Each source shows Embedded, Approximation, Unresolved or Supplied
or edited. Import a PNG beside its matching name. Use white for coverage on
black or a transparent cutout, then invert or rotate as needed. Check **Also
apply** to supply the same reference on other custom tips when you tap Done.
Cancel leaves those tips unchanged. Embedded and edited masks are protected.
Reimport older conversions from the original ZIP to use the new mapping.

Keep your source file. The importer leaves it untouched and does not embed it
in shared tips. Only import and share artwork you have permission to use.

## Resolve multiple source images

For a whole collection, pick the ZIP of brushes first. In **Import from Procreate?**
choose **Add source ZIP** and select a ZIP of your local Images folder. Review the
filled slots, remaining references and approximations. Tap **Import** once to
install the collection in a new group. Repeated group names get a number.
Settings come from the brushes. An image library alone cannot create presets.
Selected images become local editable masks and travel with later tip exports.
Only use and share images you have permission to use.

In the separate ZIP, put PNG or JPEG files at the root or directly inside
**Images**. Use **Shapes** and **Grains** directories to constrain a name to one
role. Match the referenced filename ignoring case. The checklist's appended
.png convention also works. Duplicate matches for one slot stop the import.
Embedded and already supplied pixels take priority in each component.
Supplied and embedded shapes use the archive spacing fit without the generated
shape floor. The drawing engine still clamps intervals to at least 2% of diameter.

The picker streams up to 256 MiB to a temporary file and removes it after
conversion. An isolate reads the directory (8 MiB, 4096 entries) and matching
entries only (68 MiB compressed, 64 MiB inflated, 16 MiB per image). The
decoder checks 4096 px per side before fitting a 256 px mask. Use smaller
selections if needed. No image library is installed globally.

Choose **Manage library → Export source checklist** to save a plain text list
across custom tips. Shared references appear once per role, most widely used
first. Only unresolved and generated primary and secondary sources are requested. Blank
grains and supplied or edited masks are excluded. If the same name appears
in multiple groups it is listed once. Use a single authorized PNG for each
listed path. If no image is available, a full-pressure tap on an empty layer
and a pressure ramp at a known size help compare behavior. They cannot
uniquely recover missing source pixels.

Put your .brush or .brushset files and a Sources directory together at
the root of a ZIP. Add authorized white-on-black PNG masks in
`Sources/Shapes/` or `Sources/Grains/`. Match the complete filename in
Studio, ignoring case. Keep a .png name unchanged and append .png to any
other extension. For example, a shape called `My-Nozzle.jpg` uses
`Sources/Shapes/My-Nozzle.jpg.png`. A grain called `Paper.png` uses
`Sources/Grains/Paper.png`. Export the actual pixels as PNG.

Each matching PNG fills missing slots of that role across the collection.
The importer prioritizes embedded masks and reports the number of supplied
files and filled slots. Review these numbers before confirming. No local
folders are searched. Edit the result in Studio. The new group leaves earlier
edits intact. A tip already saved with generated images keeps those images
until you replace them. A screenshot of a stroke can check appearance but
does not identify both masks uniquely.

## Combined stamps

Open **Dual brush** near the top of Studio, choose **Combine masks**, and use **Edit secondary stamp**. See [creating a native pair](BRUSH_LIBRARY.md#dual-brush). Done applies the mask to the outer draft. The primary controls pigment and clipping. Each impression samples a second mask with its own relative size, pressure, direction, jitter, shape, opacity, count and grain. New pairs use **Independent spacing**. A second arc-length cursor interpolates pressure and tilt along the input, including between primary impressions. Mask alpha accumulates by source-over or maximum coverage. Flow adjusts the influence of the chosen blend. Older pairs stay aligned to primary marks unless switched on.

This approximates the [Dual Brush controls](https://help.procreate.com/procreate/handbook/brushes/dual-brush). A stroke keeps 48 sparse 64 × 64 blocks (960 KiB of alpha and generation data) and 16 recent mask impressions. Only pixels visited by the primary are evaluated. After long gaps or eviction, older unsampled marks can be lost. Earlier paint is never recomposited when the mask advances. There is no second color or wet transport. Height modes are estimates. Old saved tips keep their original settings. Reimport to add a secondary.

## Wet paint imports

[Brush Studio Wet Mix](https://help.procreate.com/procreate/handbook/brushes/brush-studio-settings)
describes water, charge, attack, pull, grade and wetness jitter. New primary
imports with positive dynamicsMix or dynamicsWetnessJitter select the
[wet reservoir](BRUSH_ENGINE.md#wet-paint-reservoir). All 47 components in
the private sample store positive dynamicsWetAccumulation, including dry
tips. Using that value alone would change many dry imports. Three primaries
contained water, one of them with nonzero jitter. One secondary stored
water but only its mask contributes. Wet dispersion, speed of pressure
response, diffusion and the mapping of attack to pressure remain unverified.
The field counts below describe the original audit at a568a48, before
wetness jitter support.

## Field diagnostics

On import the [field inventory](../lib/procreate_audit.dart) classifies each
decoded settings key on each active component. **Compare brushes** includes
the counts and bounded key lists in the measurement JSON under
`importDiagnostics` for each component. Unknown keys come first, including
zero, null and structured values. The former `unmappedCount` now counts
unsupported, unverified and unknown entries, excluding metadata and inactive
options. A disabled parameter can still belong to an unsupported family.
No raw unknown values are copied into a tip.

For an offline report, set the input and a *new* output path. Omit the
source variable to check the archive on its own.

```sh
TIPSTROKE_AUDIT_INPUT=/absolute/path/brushes.zip \
TIPSTROKE_AUDIT_SOURCES=/absolute/path/sources.zip \
TIPSTROKE_AUDIT_OUTPUT=/absolute/path/new-report.json \
./tipstroke test --no-pub test/procreate_matrix_test.dart
```

The report uses the production binary plist decoder and validates counts
against actual converted tips. It lists each root key with decoded types
(after UID resolution and extraction of up to six points on fitted curves),
observed numeric range, true or nonzero count, occurrences by component role,
import fallback, runtime effect and exceptions. Fallback describes TipStroke,
not a verified Procreate default. No mask or string values are exported.
Keep the output private because field names can be user-defined.

| Per-occurrence status | Meaning | Private sample with supplied sources |
| --- | --- | ---: |
| mapped | Direct translation such as angle or inversion, no guarantee of mask identity | 305 |
| estimate | Editable counterpart with approximate calibration, including neutral inputs | 3,155 |
| inactive | Overridden or no applicable channel, including secondary pigment | 1,097 |
| unsupported | No implementation or unsupported code, including unused defaults | 5,178 |
| unverified | Uncertain semantics, missing image or unexpected representation | 471 |
| metadata | Identity, previews, tool history or settings for other tools | 1,175 |
| unknown | Future or undocumented key outside the inventory | 0 |

The 41 active archives and six secondary masks had 248 distinct root keys.
Reset copies and nested helper objects are excluded. This is a static
capability report. It cannot infer which defaults an artist intended.
For the private 72 px test, disabling only the new shape transforms changed
26 of 41 images and disabling only two-axis grain changed 25, with 15 in
common. The six duals all changed. A separate control with no new features
retained the earlier pixels for every saved tip.

Highest-value reference tests use the same diameter, color, masks and
transparent background. Export lossless strokes alongside the settings.
Compare an asymmetric arrow on stripes along an L and reversal for movement,
zoom and signed rotation. For pressure-dependent speed fields (23 size,
22 opacity) and end taper, draw the same pressure ramp slowly and quickly
with both abrupt and gradual lift. For pickup and glaze, cross red with
green in one stroke and after lifting, with and without a painted base.
Use widely spaced dots in a dual to isolate mask phase and overlap order.
QuickLook lacks those inputs. It cannot calibrate pressure or hue.

## Evidence and limits

This is an experimental translation. A private ZIP of 41 exports produced 41
editable tips on phone and tablet layouts. Six were combined brushes. Just one
had embedded shape and grain pixels. In a separate private test, 65 named candidate files filled 80 slots.
One grain had no match. Two different grain names had identical file bytes.
Matching names alone cannot authenticate the images. All 41 test strokes were
nonempty and distinct and matched their TipStroke round trips. No matching
Procreate render has been measured. Only synthetic data is checked in.

Public references include the
[decoder field schema](https://github.com/aumlette-lab/procreate-brush-decoder/blob/procreate-brush-decoder/src/data/procreate-brush-decoder-v1.7.json),
[archive layout and bundled source handling](https://github.com/tohsakarat/Brush-Converter/blob/main/brushset-parser.py)
and [white-on-black source convention](https://sandyseacastle.github.io/brush-converters/tools/krita-to-procreate/).
These community observations do not specify Procreate's renderer.

Both [official legacy Elements sets](https://help.procreate.com/articles/Rg2k6V-older-procreate-brushes-and-palettes)
for versions 2 and 5 contain eight brush archives and eight previews.
Clouds uses the same shape and grain filenames as the newer export. Neither
set embeds those images. Thumbnails cannot supply the missing masks.

| Feature | Translation | Fidelity boundary |
| --- | --- | --- |
| Single and set | Binary NSKeyedArchiver root in Brush.archive, sibling Shape.png and Grain.png or exact named sibling PNGs after uniquely role-labelled PNGs ending in -Shape, _Shape, -Grain or _Grain. Skip Reset, AppleDouble and __MACOSX. A direct SubNN component is read under the same metadata, pixel and component limits | One ZIP wrapper may contain brushes or sets in folders. No deeper archives, XML plists, manifest ordering or multiple/nested secondaries |
| Masks | White luminance times alpha, fitted to 256 px square. Edit, invert or replace in Studio | No thumbnails or bundled assets. Named missing masks use independently generated 128 px patterns where recognized. Unknown shapes use round and unknown grains use none. Resampling and polarity need comparison |
| Size and spacing | Estimate 12–240 px from paintSize and maxSize, otherwise start at 32 px. Modern spacing uses a nonlinear slider fit. Procedural stamps have a 3.5% floor | Match diameter manually. UI percentages and size limits are uncalibrated |
| Pressure | Positive size response sets minimum width. Positive opacity and flow responses combine into minimum opacity. Fit up to six dictionary or string points per curve in log space. Compose the overall response with size and an amplitude-weighted combination of opacity and flow exponents. Studio limits both exponents to .25–2 | Inverse responses attenuate the full scale. No independent flow curve, spline or Pencil calibration. Unknown curve forms use linear |
| Shape | Angle from radians, roundness as aspect, signed fractional bearing with angle unwrapping, seeded random start per gesture and independent X/Y flips per impression. Normalized count ×16, limited to 1–8 with jitter down to one | No azimuth or barrel roll. Distribution and fractional rotation convention are estimates |
| Jitter and scatter | Independent seeded offsets along and across the path use the modern slider fit, shape scatter becomes angular jitter up to 180°. Size and opacity jitter use seeded dabs | Spacing jitter and signed speed spacing divide plotSpacingJitter and plotSpacingSpeed by ten as in ProCraft. Distributions and random seed differ |
| Motion | Larger of smoothing and moving average sets stabilization. Speed taper or growth, speed opacity, tilt expansion, gradation and opacity, entry width and opacity ramp | No FFT filtering, activation thresholds or automatic pen-up taper. Studio can taper with falling pressure. Pencil entry takes precedence over touch |
| Grain | Depth and estimated repeat period of 64 × √scale px. Texturized uses canvas. New moving imports interpolate two-axis displacement from first contact in the rotated grain frame. At full roll, a fixed scale and heading keep the repeat stationary even through reversals. Old tips retain their original sampling unless edited. Advanced exposes grain blend, brightness, contrast, seeded phase, depth jitter, direction and size tracking. Inversion applies on import | Mask blending and height response are estimates. No independent camera rotation or material maps |
| Paint | Normal, Multiply, Screen, Add and Lighten on active-layer pixels. Opt-in linear-light buildup for Add and Screen. Seeded stamp and stroke color, secondary ink, pressure and tilt color response | Approximate glaze, pigment pickup and rim effects. No barrel roll, exact dual paths or exact source rendering presets |

[Brush Studio](https://help.procreate.com/procreate/handbook/brushes/brush-studio-settings)
describes random start, scatter, count jitter, axis flips and rolling versus dragging.
Studio exposes the translations in Advanced. Old packages with no new options
retain the former bearing and texture behavior. Reimport a copy to compare.

New imports with explicit Texturized grain (`textureApplication = 1`) use
fixed depth on both components. The importer marks depth jitter and its
minimum inactive. Moving grain keeps both controls. Missing, malformed or
unknown modes retain their earlier fallback. Saved tips and strokes keep
their settings, and Studio can still add jitter to canvas grain.
[Grain import tests](../test/procreate_grain_mode_test.dart) use a synthetic
stripe at matching positions across five stamps. This tests mode selection.
The vendor's depth response curve is still unverified.

[Shape tests](../test/shape_import_test.dart) check both parts of a synthetic
combined brush, angle wraparound, deterministic flips and a vertical stripe mask.
Across 41 same-seed ramps, 36 new imports with supplied masks and 35 without
changed pixels. All 82 previously saved tips retained their exact earlier pixels.
A changed image alone gives no measure of agreement with Procreate.

An artist-provided studio photograph gave a rough check for a cloud brush.
Modern slider fits reproduced 21% spacing and 23% jitter on both axes.
On an 800 × 400 transparent test canvas, draw a sine arc from 17% to 83%
of the width, with amplitude 10.5% of the height, pressure .45 to 1 and back
and tilt .42 radians. The new white stroke on gray measured .47 height/width.
The reference photo measured .51 and the old zigzag screenshot .34, using a
22% threshold between the 5th and 99th luminance percentiles in each cropped
stroke region. The gestures differ. This checks footprint only. For the full
collection, 36 generated shapes and 26 grains served 40 and 32 tips respectively.
A sparse pair of identical masks uses half depth to avoid losing both masks'
detail in multiplication. Existing source pixels are retained.

The converter creates validated version 2 stamp packages. The shared renderer defaults both directional jitter controls to zero for existing packages. A bounded importDiagnostics map in each component records unknown field counts, up to 64 field names, and known omissions. A field being read does not guarantee its rendering is identical. Unknown archive values and the original keyed object graph are never exported. Writing Procreate files requires a separate NSKeyedArchiver encoder, version and texture conventions, owned source images and tests on Procreate itself.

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

## Spray and filtering check

Shape and texture filter flags select independent bilinear sampling in Studio.
Both modes of filtered input use one approximation. Earlier tips default to
nearest sampling. Shapes clamp and repeating grain wraps. A generated spray
uses a continuous film plus finer particles and, with generated moving mist,
70% of the requested grain depth to avoid large holes. The brush name never
selects a renderer. Reimporting creates an independent copy.

Run `./tipstroke test test/mask_sampling_test.dart`. Compare red on white at
44 and 180 px diameter at .25, .6 and 1 pressure. Sample perpendicular to
a straight portion. Average red minus green over the path length and divide
the profile area by its peak for equivalent width W. Measure the central
24% of W for coverage and holes below .15. Measure the width between 90%
and 10% of peak on each flank. Subtract a Gaussian blur along the path
(sigma W/10) and measure the first half-correlation distance in the outer
band from .36 to .73 W. Normalize these distances by W before comparing zooms.
The two private screenshots show roughly .83 and .28 center coverage with
zero and 40% holes. A 180 px .6 pressure test went from .40 to .88 coverage
and from 38% holes to zero. Its edge transition was .55 W versus .65 W in
the reference. Texture correlation fell to .018 W versus .022 W. Different
gestures, pressure, zoom and JPEG artifacts limit this screening comparison.
Keep the original screenshot and always compare unmodified before/after data.

## Repeating the collection check

Run `./tipstroke test --dart-define=BRUSH_COMPARISON=/absolute/path/Brushes.zip test/brush_comparison_test.dart`
locally. The test prints the temporary directory holding private color sheets on
white and dark backgrounds, up to ten tips each. It draws a full pressure tap and
straight lines at 25%, 60% and 100% with an 84 px diameter, zero tilt and
one sample per pixel. Every replay after tip exchange must match exactly.
Use the same diameter and gestures for reference exports. Compare on a
common pixel grid. The sheets can clip unusually
wide scatter. Delete private sheets after review. Without an input the test
uses the original synthetic fixture and writes no files.

### Community comparisons

- [ProCraft](https://github.com/bearcraft-studios/procraft/blob/HEAD/crates/engine/src/brushfile.rs)
  (MIT or Apache 2.0) separates shape and grain filtering and supports a
  second tip and a stroke builder. Its spacing and jitter curves agree with
  the modern slider fits. [Issue 353](https://github.com/bearcraft-studios/procraft/issues/353)
  describes individual tests, without establishing a general pixel match.
- [Brush Bridge](https://github.com/CanderFlower/brush-bridge/blob/HEAD/brush_bridge/formats/procreate.py)
  (MIT) tries a local library before approximating built-ins. Its pressure
  flow and opacity labels differ from ProCraft's. Isolate these effects
  with controlled pressure ramps before changing their interpretation.
- [Brush Converters](https://github.com/sandyseacastle/brush-converters/blob/HEAD/lib/krita/from-procreate.js)
  (MIT) maps settings into Krita and can use generated grains.
  [Brushkit](https://github.com/pmwoz/brushkit) (MIT) is for reading tips
  and previews. [Procreate Brush Decoder](https://github.com/aumlette-lab/procreate-brush-decoder)
  documents UI controls and claims MIT in its README. No standalone license
  was verified for that project. No third-party code or textures were copied.

## Stamp blending and luminous brushes

In Tip Studio, open Advanced with Placement set to Stamps and Build up
across strokes enabled. Stamp blend selects the active-layer operation.
Add and Screen expose **Linear light**. Enable it on an existing tip and
choose Done. No reimport is needed. When switched off, the previous
**Blend lightness** setting is available again. Old packages and retained
gestures keep their original behavior. The new optional stamp flag
`linearEmission` takes precedence over `luminanceBlend` without deleting it.

New imports read extendedBlend2, extendedBlend and blendMode in that order.
Codes 3 and 2 with blendGammaCorrect enable linear light. Supplied and
embedded masks keep priority. This is a visual approximation informed by
the [handbook](https://help.procreate.com/procreate/handbook/brushes/brush-studio-settings)
and photographs, not a measured transfer curve. Within one contact, Screen
accumulates premultiplied linear RGB per channel. The contact then mixes
with the original active-layer pigment using Add or Screen. Maximum-transfer
glazes use their strongest coverage. Color pickup samples pre-contact pigment
so emitted brightness does not feed back into the next stamp. Generic native
Add, layer blending, linked inks, erasing and even paint remain unchanged.

Use a clear layer over white paper for saturated red, green and black.
Cross red with green on that same layer for yellow. Pale colors can build
toward white. Add cannot brighten opaque white paint. An already white
filled layer and white paper behind a blank layer are different inputs.

The [Brush Studio handbook](https://help.procreate.com/procreate/handbook/brushes/brush-studio-settings) describes six rendering modes. In Advanced → Paint transfer, Light and Uniform glaze cap each pixel at its strongest coverage within a contact. Intense and Heavy glaze accumulate, with stronger pressure response for Heavy. Uniform and Intense blending pick up current active-layer color when Pigment pickup is enabled. Diluted glazes sample the pre-stroke color. A bounded reservoir per mirror copy samples each stamp center. Charge controls falloff by distance (zero keeps the legacy unlimited supply), Attack adjusts pressure response and Grade affects uptake. Wet and burnt edges change radial coverage and darkening. These are dry raster estimates without diffusion, paper simulation or exact vendor transfer curves. Zero speed still deposits pigment, and the entry ramp uses up to four diameters. The test pad and live canvas use the same path.

For new Light and Uniform glaze imports the archived flow controls the coverage ceiling, even with generated replacement shapes. The reduction for overlapping procedural marks applies only to other rendering modes. In a secondary mask flow controls blend influence, so stronger flow can reduce coverage. [Flow tests](../test/glaze_flow_test.dart) isolate opacity, pressure and flow in single and overlapping impressions. Saved flows and edited tips are unchanged. Reimport the original to use the corrected mapping.

The private 41-tip audit found five Add, one Screen, one Multiply, one Lighten
and 33 Normal tips. Of three lightness requests, two use Add or Screen.
[Stamp tests](../test/stamp_blending_test.dart) check primary color buildup,
pressure, exchange, undo and replay. The two affected imports are Lightpen and Bokeh Lights.
Only Lightpen has a photographic reference. A calibrated comparison still
requires matching color, pressure and canvas layer contents.

## Screenshots for referenced masks

Use **Export source checklist** or the comparison report to identify a
shared source. In Procreate open the named brush and its Shape or Grain
editor. Capture a clear, unobscured image you have permission to use.
In TipStroke choose **Edit tip → Source images** for that brush, then
**Crop shape screenshot** or **Crop grain screenshot** under the matching
reference. The file hint comes from the archive name and can differ from
the UI label. No renaming or ZIP preparation is needed.

Drag the crop edges to the source square, excluding UI and borders.
Preview the coverage, invert if needed and accept. White paints and
black leaves gaps. If appropriate, check **Also apply** to fill matching
approximations and unresolved references across the library. Save with
**Done**. Other supplied, edited and embedded masks remain untouched.
The 256 px working mask inherits screenshot sampling and compression.
Keep the original. An authorized original image is preferable.

New imports with missing sources use less opaque cloud lobes, a lighter
mist texture and a narrower spray film. Existing saved masks stay intact.
Import again into a new numbered group to compare before deleting anything.
These remain independent procedural estimates. A matching filename or
average mask intensity does not establish source identity or stroke fidelity.

## Testing accent and color dynamics

Select a stamp tip in **Edit tip**. Pick the primary ink and **Accent**.
When all accent inputs are off, choosing an accent enables **Accent per
stamp** at 50%. Set it back to zero for an unmodulated primary ink. To
isolate a response, set the other color amounts and Accent mix to zero.

* **Accent per stamp** mixes a different proportion into each impression.
  Increase spacing to see the individual colors.
* **Stroke accent** chooses one proportion for a whole stroke. Draw several
  strokes. Its seed is retained when editing the last gesture.
* **Pressure accent** and **Tilt accent** move toward the accent with
  pressure or angle away from vertical. Negative values reverse the input.
  The comparison sheets use zero tilt, so test tilt with a stylus.
* Compare with red #FF3030 and blue #0066FF on white and dark paper.
  Pressure hue at 100% traverses one hue circle. Pressure saturation at
  100% moves from gray to fully saturated. Positive brightness moves
  toward white at low pressure and black at high pressure.

These approximate the separate color inputs described in the
[Procreate handbook](https://help.procreate.com/procreate/handbook/brushes/brush-studio-settings).
The importer reads jitterSecondary and jitterStrokeSecondary, stroke HSV
and lightness/darkness jitter, and pressure/tilt hue, saturation, brightness
and secondary color amounts. Curves, tilt thresholds, color space,
barrel roll and exact random distributions can differ. TipStroke uses
the saved tip accent as secondary ink. Existing saved tips retain their
previous behavior until edited or imported into a fresh group.

In the private set, none of 41 primary tips requested nonzero secondary
amounts. Two used pressure hue, one also used pressure saturation and
one used per-stroke hue. Reimport to pick up these mappings. [Color
tests](../test/stamp_color_test.dart) cover import, Studio edits, real
pixels, exchange, last-stroke replay and undo.

## Local source library

Choose **Manage library → Local source library → Install ZIP** or select
**Add source ZIP** during review and check **Remember ZIP on this device**.
The default remains a one-time selection. Manage shows installed size and
offers replacement or removal. Future imports use embedded images first and
resolve missing names against one local ZIP. If it cannot provide any matches,
review shows the normal fallback and permits a different ZIP. Existing tips
keep their own resolved masks, including in tip exports.

The staged file sits beside brush preferences and replaces the active file by
rename after index validation. No archive paths are extracted. Case-insensitive
role collisions and JPEG/PNG aliases are rejected before installation. Only
requested images incur decompression, CRC, signature and decode checks.
The local ZIP itself is never included in a tip export.

## Library preview

Under **Edit tip → Library preview**, choose **Auto**, **Stroke** or
**Stamp** for texture-capable tips. Adjust the specimen with minus and plus.
Reset restores automatic sizing. The live drawing pad remains a separate test
of how the brush paints. Pixel and special effect brushes retain their own
previews.

The [Brush Studio preview controls](https://help.procreate.com/procreate/handbook/brushes/brush-studio-settings)
describe a single shape or a pressure stroke. A boolean `stamp` explicitly
selects one of those. With the field absent, Auto shows a stamp for separate
placement spaced at least one diameter apart. TipStroke stores the override
in `previewMode` and the optional relative size in `previewSize` (0–1).
Neither setting modifies the canvas diameter or stroke. Previously imported
tips can be configured manually or reimported to read the original metadata.

Stamps show the centered primary shape, independent of plot scatter. Image
stamps use the engine's shape sampler at 4 × 4 subpixels inside a 54 px
maximum square. Other stamps use a single centered contact on a temporary
brush. Strokes use the canvas engine with the usual pressure ramp. Relative
size maps to 10–54 px for stamps and 4–34 px for strokes with square-root
compression and room for lateral motion. These are display estimates.
Vendor pressure, tilt and wet preview overrides remain metadata.

Rendering keeps the existing async 216 × 60 buffer and per-widget image
lifetime. The Studio preview is built only when expanded. Private host tests
covered 41 reference tips and 18 independent community tips with five explicit
stamp previews, including export and reimport. None of those files ship here.
