# Color tools and Procreate reference checklist

Research date: 2026-11-14. Sources below are the current official Procreate for iPad handbook, not Pocket. This is a feature inventory, not a claim of Procreate format or pixel-for-pixel compatibility. Implementation status refers to Android; iOS has not been extended by this change.

## Layer blending

The handbook lists Normal plus these families. Its current version distinguishes Darken from the legacy Shade behavior. [Official blend-mode list](https://help.procreate.com/procreate/handbook/layers/layers-blend).

| Family | Implemented in TipStroke | Not yet implemented |
| --- | --- | --- |
| Normal | Normal | — |
| Darken | Multiply, Darken, Color Burn | Shade, Linear Burn, Darker Color |
| Lighten | Lighten, Screen, Color Dodge, Add | Lighter Color |
| Contrast | Overlay, Soft Light, Hard Light | Vivid Light, Linear Light, Pin Light, Hard Mix |
| Difference | Difference, Exclusion | Subtract, Divide |
| Color | Hue, Saturation, Color, Luminosity | — |

Drag **Blend** in a layer’s controls or tap it to open the [docked wheel](INPUT.md#blend-mode-comparisons). Flick to scroll and touch to stop. Layers returns when the wheel settles. The wheel stays open with the draft selected. Drag it again to compare more modes, then tap outside to keep your choice. Modes apply to raster and image layers, persist through save/load and duplication, and participate in undo/redo, image/animation exports, frame thumbnails, process replay, and composite color sampling. Layer thumbnails show the layer's own content without a backdrop. Opacity retains its existing control.

The samples in Layers and the wheel show two opaque circles on transparency. The lower circle stays coral (`#ED6A5A`) and the upper circle stays blue (`#75A7FF`) outside their overlap. Only the overlap uses the selected mode, with blue over coral. For Color Burn it becomes `#D81B5A`. The sample stays the same across themes and document backgrounds. The live canvas preview includes the drawing’s actual layers and background.

The 17 implemented modes use Android's native compositor (API 29+). The remaining modes need a dedicated compositor with bounded tile caching and matching export behavior. In particular, Shade is not silently mapped to Darken. No bitmap scans or canvas-sized painting copies are added to pointer handling. Non-normal ink previews use the existing native raster preview path so they are composited with their layer.

## Color selection and filling

The shared Colors and Canvas background pickers show Wheel, Classic, Values and Harmony as adjacent icons. Tap an icon to switch modes. The accent fill marks the selected mode. Long press an icon to see its name.

Procreate's selection/fill features include Disc, Classic, Harmony, Value and Palettes interfaces; primary and secondary colors; previous-color switching; ten-color history; a detachable Color Companion; eyedropper sampling; ColorDrop and SwatchDrop; fill threshold, Continue Filling/Recolor, and selection color filling. [Color interface](https://help.procreate.com/procreate/handbook/colors/colors-interface).

TipStroke already supplies wheel/classic/value pickers, HSV/RGB/hex input, ten-color history, an eyedropper, a saved color shelf, drawing-derived palettes, and ColorDrop. These are existing capabilities, not full behavioral parity with every Procreate feature above.

**Added:** Harmony tab with Complementary, Split Complementary, Analogous, Triadic and Tetradic schemes. Edit the anchor with the wheel, then tap a suggestion to use it. Picking a suggestion preserves the anchor; save the selected color with the existing saved-palette action. Saturation and brightness follow the anchor. [Harmony reference](https://help.procreate.com/procreate/handbook/colors/colors-harmony).

## Palette management

Procreate has compact/card views, named swatches, create/replace/delete/reorder swatches, a palette library, active/default palettes, create/rename/duplicate/delete/reorder palettes, palette creation from camera/photos/files, and palette import/export/sharing. [Palette reference](https://help.procreate.com/procreate/handbook/colors/colors-palettes).

In **Colors → Palettes**, **Import palette** reads GIMP GPL, Adobe ASE 1.0 with RGB swatches, and UTF-8 TXT or HEX lists of six-digit RGB values with optional # prefixes, separated by whitespace or commas. Files can contain up to 64 distinct colors and must fit within 256 KiB. Duplicate colors are combined in file order. Other formats, including Procreate .swatches, are unsupported.

**From image** opens the preferred photo picker. Drag the handles to sample a region or keep the full frame. **Generate** ranks similar colors by alpha-weighted frequency on a scaled first frame, skipping nearly transparent pixels and close matches. Preview up to eight by default and adjust up to sixteen when available. Both flows let you rename the palette and tap swatches to exclude or restore them. **Save palette** adds a new active collection without changing the selected ink or any existing collection. Processing stays on device.

## Color adjustments and profiles

Procreate's color adjustments include Hue/Saturation/Brightness, Color Balance with shadows/midtones/highlights, Curves with histogram and RGB channels, and editable Gradient Maps. These layer adjustments remain unimplemented here; HSV picker controls select brush colors rather than transform painted pixels. [Color adjustments](https://help.procreate.com/procreate/handbook/adjustments/adjustments-color).

Procreate also supports sRGB, Display P3, CMYK and custom profiles. TipStroke remains 8-bit premultiplied sRGB; wide-gamut and print-profile workflows require explicit format/rendering work. [Color profiles overview](https://help.procreate.com/procreate/handbook/colors).

## Related painting and effects

Color-related Brush Studio controls include stamp/stroke color jitter, pressure/tilt color dynamics, secondary-color variation, wet mixing, rendering blend mode, luminance blending and burnt edges. TipStroke's existing brush engines are documented in [BRUSH_ENGINE.md](BRUSH_ENGINE.md); this change does not implement all of these brush controls. [Brush Studio settings](https://help.procreate.com/procreate/handbook/brushes/brush-studio-settings).

Adjacent Procreate effects include Gaussian/Motion/Perspective Blur, Noise, Sharpen, Bloom, Glitch, Halftone, Chromatic Aberration, Liquify and Clone. They are listed for completeness and are not implemented by this color change. [Adjustments overview](https://help.procreate.com/procreate/handbook/adjustments).
