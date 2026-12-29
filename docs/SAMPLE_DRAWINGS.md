# Sample drawings

Open **Samples** in Drawings. Viewing, panning, zooming or selecting leaves the sample intact. The first artwork change publishes a new drawing in Drawings. Later edits, undo and redo stay in that drawing. **Save a copy** also works before you edit.

Use **Gallery options → Select drawings** in the gallery or inside Samples. You can export, duplicate or move selected samples to Trash. A restored Trash item is an independent drawing. **Delete Samples** hides the group. Use **Gallery options → Restore Samples** to show the bundled examples again, even offline. Copies and older working files are kept separately.

| Drawing | Try this |
| --- | --- |
| Paper moon | Turn the pages right to left. Reveal the blue pencil layout, hide the Ink silhouettes, or adjust the Multiply screentone and Screen rain. |
| Moon garden | Read left to right. Toggle the Ben Day dots, adjust the purple shadow layer, or redraw the lettering. |
| Will-o’-the-wisp | Scrub 12 cels with a shared night sky. Hide the dithered firefly trails. |
| Still water | Paint on the 64 × 64 lake behind the pines. Compare Screen reflections with the Add star. |
| Night watch | Move a lighthouse path or change its fill in the SVG editor. |
| Star chart | Hide the constellation, move the source photograph, or adjust the Soft Light wash. |
| In orbit | Scrub 14 paper-plane poses above seven seconds of ISS footage. Hide the stars and flight path independently. |
| High tide | Change the opacity of the Bubbles layer or add seaweed over the imported GIF. |

The seven layered projects use the ordinary editable project importer. Brush marks are paint on named layers. The editor's in-memory stroke history ends on save and close. The SVG opens as editable vector paths.

## Artwork and sources

The [sample builder](../tool/build_samples_test.dart) uses TipStroke's factory tips, pressure input, lasso selections, layer controls and animation tools. The small sprite sheets in [tool/samples](../tool/samples) specify the colour runs to paint with Pixel pencil. The jellyfish is an original animated GIF. The lighthouse uses separate SVG shapes.

The video and still are from NASA's ISS High Definition Earth Viewing camera, [Earth Views from the International Space Station](https://images.nasa.gov/details/Earth%20Views%20from%20the%20International%20Space%20Station), April 30, 2019. The video is a silent excerpt from 00:14 to 00:21. The photo is a frame at 02:14. Both were scaled to 768 × 432. The drawing overlays are TipStroke additions.

## Refresh the collection

For each replacement, update the artwork and cover and increment only that drawing’s revision in [SampleDrawing](../lib/sample_drawings.dart). Keep revisions stable for unchanged drawings. To retire a project, remove its entry and assets. At launch TipStroke discards working files for retired revisions and preserves saved copies.

## Rebuild

On Linux with Flutter 3.50.1, ffmpeg and ffprobe available, run the following from the repository root.

```sh
flutter pub get
flutter test tool/build_samples_test.dart
flutter test test/sample_drawings_test.dart
```

The builder overwrites the seven packaged projects and their gallery covers. Full-size previews go to build/. Project and media IDs are newly generated with each export. Inspect the previews before committing regenerated assets.
