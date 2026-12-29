import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_preferences.dart';
import 'package:ink_lab/layer_preview_options.dart';
import 'package:ink_lab/layer_thumbnail.dart';
import 'package:ink_lab/sketch.dart';

class _CountingSketch extends Sketch {
  _CountingSketch() : super(width: 4096, height: 4096);
  int snapshots = 0;
  @override
  Map<int, Uint32List> layerThumbnailTiles(int index) {
    snapshots++;
    return super.layerThumbnailTiles(index);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  Future<void> waitForImage(WidgetTester t, {ui.Image? previous}) async {
    for (var i = 0; i < 80; i++) {
      await t.pump(const Duration(milliseconds: 16));
      final raw = t.widgetList<RawImage>(find.byType(RawImage)).firstOrNull;
      if (raw?.image != null && raw?.image != previous) return;
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 3)),
      );
    }
    fail('Thumbnail did not finish drawing');
  }

  Future<List<int>> rgba(WidgetTester t, ui.Image image, int x, int y) async {
    final bytes = await t.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
    );
    final offset = (y * image.width + x) * 4;
    return bytes!.buffer.asUint8List(bytes.offsetInBytes + offset, 4).toList();
  }

  test(
    'layer preview choices survive reopening the editor preferences',
    () async {
      final directory = Directory.systemTemp.createTempSync('layer-previews');
      addTearDown(() => directory.deleteSync(recursive: true));
      final prefs = await BrushPreferences.load(directory);
      expect(prefs.layerPreviews, defaultLayerPreviews);
      prefs.layerPreviews = (
        background: LayerPreviewBackground.none,
        artworkOnly: true,
      );
      await prefs.save();
      expect(
        (await BrushPreferences.load(directory)).layerPreviews,
        prefs.layerPreviews,
      );
    },
  );

  testWidgets(
    'artwork framing finds faint ink across tiles, clips padding and follows rotation',
    (t) async {
      final cache = LayerThumbnailCache();
      addTearDown(cache.dispose);
      final doc = Sketch(width: 132, height: 130)
        ..galleryRotationQuarterTurns = 1;
      doc.addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)
          ..[0] = 0x00ffffff
          ..[126 * 128 + 124] = 0x01ff0000,
        3: Uint32List(Sketch.tilePixels)
          ..[128 + 3] = 0xff00ff00
          ..[128 + 4] = 0xff0000ff
          ..[256] = 0xff0000ff,
      });
      Future<void> show() => t.pumpWidget(
        MaterialApp(
          home: Center(
            child: LayerArtworkThumbnail(
              doc: doc,
              index: 0,
              size: 40,
              cache: cache,
            ),
          ),
        ),
      );
      await show();
      await waitForImage(t);
      final image = find.byType(RawImage);
      final whole = t.widget<RawImage>(image).image!;
      cache.options.value = (
        background: LayerPreviewBackground.black,
        artworkOnly: true,
      );
      await waitForImage(t, previous: whole);
      final cropped = t.widget<RawImage>(image).image!;
      expect((cropped.width, cropped.height), (8, 4));
      expect(t.getSize(find.byType(LayerPreviewBackdrop)), const Size(20, 40));
      expect(await rgba(t, cropped, 0, 0), [255, 0, 0, 1]);
      expect(await rgba(t, cropped, 7, 3), [0, 255, 0, 255]);
      cache.options.value = defaultLayerPreviews;
      await t.pump();
      expect(t.widget<RawImage>(image).image, same(whole));
      cache.options.value = (
        background: LayerPreviewBackground.canvas,
        artworkOnly: true,
      );
      doc.addFrame();
      await show();
      expect(image, findsNothing);
      expect(
        t.getSize(find.byType(LayerPreviewBackdrop)).aspectRatio,
        closeTo(130 / 132, .001),
      );
      doc.addImportedTiles(0, {
        1: Uint32List(Sketch.tilePixels)..[1] = 0xffffffff,
      });
      await show();
      await waitForImage(t);
      final dot = t.widget<RawImage>(image).image!;
      expect((dot.width, dot.height), (1, 1));
    },
  );

  testWidgets(
    'changing preview backgrounds paints behind the same cached image',
    (t) async {
      final doc = _CountingSketch()..setBackground(0xff336699, 1);
      doc.addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)..[0] = 0xffff0000,
      });
      final cache = LayerThumbnailCache();
      addTearDown(cache.dispose);
      final key = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          home: Center(
            child: RepaintBoundary(
              key: key,
              child: LayerArtworkThumbnail(
                doc: doc,
                index: 0,
                size: 40,
                cache: cache,
              ),
            ),
          ),
        ),
      );
      await waitForImage(t);
      final ink = t.widget<RawImage>(find.byType(RawImage)).image!;
      for (final (background, expected) in [
        (LayerPreviewBackground.canvas, [51, 102, 153, 255]),
        (LayerPreviewBackground.none, [0, 0, 0, 0]),
        (LayerPreviewBackground.black, [0, 0, 0, 255]),
        (LayerPreviewBackground.white, [255, 255, 255, 255]),
        (LayerPreviewBackground.checkerboard, [199, 199, 199, 255]),
      ]) {
        cache.options.value = (background: background, artworkOnly: false);
        await t.pump();
        final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(key));
        final image = (await t.runAsync(() => boundary.toImage()))!;
        expect(await rgba(t, image, 17, 17), expected, reason: background.name);
        if (background == LayerPreviewBackground.checkerboard) {
          expect(await rgba(t, image, 21, 17), [238, 238, 238, 255]);
        }
        image.dispose();
        expect(t.widget<RawImage>(find.byType(RawImage)).image, same(ink));
      }
      expect(doc.snapshots, 1);
      expect(doc.effectiveBackground, 0xff336699);
    },
  );

  testWidgets(
    'hidden thumbnail scans yield to pen input and visible rows can still finish',
    (t) async {
      final doc = _CountingSketch(), cache = LayerThumbnailCache();
      addTearDown(cache.dispose);
      final ink = Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0xff3366cc);
      doc.addImportedTiles(0, {0: ink, 1: ink});
      final ratio = t.view.devicePixelRatio;
      cache.pauseBackground(true);
      cache.warm(doc, 0, ratio);
      expect(doc.snapshots, 0);
      cache.pauseBackground(false);
      cache.warm(doc, 0, ratio);
      expect(doc.snapshots, 1);
      cache.pauseBackground(true);
      await t.pump();
      expect(t.binding.transientCallbackCount, 0);
      await t.pumpWidget(
        MaterialApp(
          home: LayerArtworkThumbnail(
            doc: doc,
            index: 0,
            size: layerThumbnailSize,
            cache: cache,
          ),
        ),
      );
      await waitForImage(t);
      final before = t.widget<RawImage>(find.byType(RawImage)).image!;
      await t.pumpWidget(const SizedBox.shrink());
      cache.pauseBackground(false);
      cache.warm(doc, 0, ratio);
      await t.pumpWidget(
        MaterialApp(
          home: LayerArtworkThumbnail(
            doc: doc,
            index: 0,
            size: layerThumbnailSize,
            cache: cache,
          ),
        ),
      );
      expect(t.widget<RawImage>(find.byType(RawImage)).image, same(before));
      expect(doc.snapshots, 1);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('reopening or dragging opacity reuses the checked tile map', (
    t,
  ) async {
    final doc = _CountingSketch(), cache = LayerThumbnailCache();
    final ratio = t.view.devicePixelRatio;
    final tile = Uint32List(Sketch.tilePixels)..[10] = 0xff123456;
    doc.addImportedTiles(0, {for (var i = 0; i < 500; i++) i: tile});
    cache.warm(doc, 0, ratio);
    expect(doc.snapshots, 1);
    final panel = MaterialApp(
      home: Center(
        child: LayerArtworkThumbnail(
          doc: doc,
          index: 0,
          size: layerThumbnailSize,
          cache: cache,
        ),
      ),
    );
    await t.pumpWidget(panel);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpWidget(panel);
    expect(doc.snapshots, 1);
    for (var i = 0; i < 10; i++) {
      doc.previewLayerAppearance(0, i / 10, LayerBlendMode.normal);
      cache.warm(doc, 0, ratio);
    }
    expect(doc.snapshots, 1);
    doc.clearLayerAppearancePreview();
    doc.start(const Offset(30, 30), 1, 0, 0);
    doc.finish();
    cache.warm(doc, 0, ratio);
    expect(doc.snapshots, 2);
    doc.undo();
    cache.warm(doc, 0, ratio);
    expect(doc.snapshots, 3);
    await t.pumpWidget(const SizedBox.shrink());
    cache.dispose();
    await t.pump();
  });

  testWidgets(
    'a hairline between nearest-sample centers survives on an 8192 canvas',
    (t) async {
      final doc = Sketch(width: 8192, height: 8192);
      final tile = Uint32List(Sketch.tilePixels);
      for (var y = 0; y < Sketch.tileSize; y++)
        tile[y * Sketch.tileSize + 18] = 0xffff0000;
      doc.addImportedTiles(0, {0: tile});
      await t.pumpWidget(
        MaterialApp(
          home: Center(
            child: LayerArtworkThumbnail(doc: doc, index: 0, size: 39),
          ),
        ),
      );
      await waitForImage(t);
      final image = t.widget<RawImage>(find.byType(RawImage)).image!;
      final pixel = await rgba(t, image, 0, 0);
      expect(pixel[0], 255);
      expect(pixel[1], 0);
      expect(pixel[3], greaterThan(8));
      expect(await rgba(t, image, image.width - 1, image.height - 1), [
        0,
        0,
        0,
        0,
      ]);
      expect(doc.allocatedTileCount, 1);
    },
  );

  testWidgets(
    'opacity drags reuse the raster, empty cels and new ink refresh it',
    (t) async {
      final doc = Sketch(width: 40, height: 40);
      final filled = Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0x806600cc);
      doc.addImportedTiles(0, {0: filled});
      Future<void> show() => t.pumpWidget(
        MaterialApp(
          home: Center(
            child: LayerArtworkThumbnail(doc: doc, index: 0, size: 39),
          ),
        ),
      );
      await show();
      await waitForImage(t);
      final first = t.widget<RawImage>(find.byType(RawImage)).image!;
      final swatch = await rgba(t, first, 1, 1);
      expect(swatch[0], closeTo(102, 1));
      expect(swatch[2], closeTo(204, 1));
      expect(swatch[3], 128);
      for (var i = 1; i <= 8; i++) {
        doc.setLayerOpacity(0, i / 10);
        await show();
        expect(t.widget<RawImage>(find.byType(RawImage)).image, same(first));
      }
      doc.addFrame();
      await show();
      expect(find.byType(RawImage), findsNothing);
      doc.addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)
          ..fillRange(0, Sketch.tilePixels, 0xff00ff00),
      });
      await show();
      await waitForImage(t);
      final second = t.widget<RawImage>(find.byType(RawImage)).image!;
      expect(await rgba(t, second, 3, 3), [0, 255, 0, 255]);
      doc.selectFrame(0);
      await show();
      await waitForImage(t, previous: second);
      final restored = t.widget<RawImage>(find.byType(RawImage)).image!;
      expect(await rgba(t, restored, 1, 1), swatch);
    },
  );
  testWidgets(
    'shared solid tiles match independent buffers across partial thumbnail bins',
    (t) async {
      final tile = Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0x8055aa33);
      final other = Uint32List.fromList(tile)..[1] = 0xff0000ff;
      Future<Uint8List> preview(bool shared) async {
        final doc = Sketch(width: 515, height: 219);
        doc.addImportedTiles(0, {
          for (var i = 0; i < doc.tileCount; i++)
            i: i == 3
                ? other
                : shared
                ? tile
                : Uint32List.fromList(tile),
        });
        await t.pumpWidget(
          MaterialApp(
            home: LayerArtworkThumbnail(doc: doc, index: 0, size: 39),
          ),
        );
        await waitForImage(t);
        final image = t.widget<RawImage>(find.byType(RawImage)).image!;
        final data = await t.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
        );
        await t.pumpWidget(const SizedBox.shrink());
        return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      }

      expect(await preview(true), orderedEquals(await preview(false)));
    },
  );

  testWidgets(
    'a dense 8192 preview yields and cancels when its row is replaced',
    (t) async {
      final doc = Sketch(width: 8192, height: 8192);
      // Reuse a committed tile buffer so the fixture exercises every dense source
      // coordinate without duplicating 256MB of test data.
      final full = Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0xffdb331f)
        ..[4096] = 0xff00cc44;
      doc.addImportedTiles(0, {
        for (var i = 0; i < doc.tileCount; i++) i: full,
      });
      Future<void> show(Sketch sketch) => t.pumpWidget(
        MaterialApp(
          home: Center(
            child: LayerArtworkThumbnail(doc: sketch, index: 0, size: 39),
          ),
        ),
      );
      await show(doc);
      await t.pump(const Duration(milliseconds: 16));
      expect(find.byType(RawImage), findsNothing);
      final next = Sketch(width: 16, height: 16);
      next.addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)
          ..fillRange(0, Sketch.tilePixels, 0xff00cc44),
      });
      await show(next);
      await waitForImage(t);
      final result = t.widget<RawImage>(find.byType(RawImage)).image!;
      expect(await rgba(t, result, 3, 3), [0, 204, 68, 255]);
      expect(t.takeException(), isNull);
    },
  );
}
