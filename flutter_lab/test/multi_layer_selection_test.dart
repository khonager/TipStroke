import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/document_settings.dart';
import 'package:ink_lab/photo_layer.dart';
import 'package:ink_lab/selection_geometry.dart';
import 'package:ink_lab/sketch.dart';

void put(Sketch doc, int layer, int x, int color) {
  doc.addImportedTiles(layer, {
    0: Uint32List(Sketch.tilePixels)..[8 * Sketch.tileSize + x] = color,
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('selected paint layers erase live, cancel, and undo together', () {
    final doc = Sketch(width: 128, height: 128);
    for (var i = 0; i < 4; i++) {
      if (i > 0) doc.addLayer();
      put(doc, i, 9, 0xffaa4422);
    }
    doc
      ..selectLayer(1)
      ..toggleLayerSelection(0)
      ..toggleLayerSelection(2)
      ..setAlphaLocked(2, true)
      ..tool = DrawingTool.eraser
      ..size = 32;
    final history = doc.undoCount;
    void start() => doc.start(const Offset(9, 8), 1, 0, 0);
    void expectSelected(Sketch drawing, int value) {
      expect(drawing.layerPixel(0, 9, 8), value);
      expect(drawing.layerPixel(1, 9, 8), value);
      expect(drawing.layerPixel(2, 9, 8), 0xffaa4422);
      expect(drawing.layerPixel(3, 9, 8), 0xffaa4422);
    }

    start();
    expectSelected(doc, 0);
    expectSelected(
      Sketch()..restoreFromDisk(doc.snapshotForDisk()),
      0xffaa4422,
    );
    doc.cancel();
    expectSelected(doc, 0xffaa4422);
    expect(doc.undoCount, history);
    start();
    expect(doc.finish(), isTrue);
    expect(doc.undoCount, history + 1);
    doc.undo();
    expectSelected(doc, 0xffaa4422);
    doc.redo();
    expectSelected(doc, 0);
  });

  test(
    'mixed erasing edits the transformed photo mask and paint in one undo',
    () async {
      final source = img.encodePng(
        img.Image(width: 20, height: 16, numChannels: 4)
          ..clear(img.ColorRgba8(30, 60, 90, 255)),
      );
      final photo = PhotoLayer.fromMetadata({
        'width': 20,
        'height': 16,
        'x': 10,
        'y': 8,
        'scale': 1,
        'angle': 0,
        'stretchX': 1,
        'stretchY': 1,
        'filtered': false,
        'imageBytes': source.length,
        'masks': [],
      }, source);
      final doc = Sketch(width: 32, height: 32);
      expect(await doc.placePhoto(0, photo, importing: true), isTrue);
      doc.addLayer();
      put(doc, 1, 9, 0xfffedcba);
      doc
        ..toggleLayerSelection(0)
        ..tool = DrawingTool.eraser
        ..size = 4;
      final history = doc.undoCount;
      void start() => doc.start(const Offset(9.5, 8.5), 1, 0, 0);
      start();
      expect(doc.erasingPhoto, isTrue);
      expect(doc.layerPixel(0, 9, 8), 0);
      expect(doc.layerPixel(1, 9, 8), 0);
      final cancelled = doc.finishPhotoEraser();
      doc.cancel();
      expect(await cancelled, isFalse);
      expect(doc.layerPixel(0, 9, 8), 0xff1e3c5a);
      expect(doc.layerPixel(1, 9, 8), 0xfffedcba);

      start();
      expect(await doc.finishPhotoEraser(), isTrue);
      expect(doc.undoCount, history + 1);
      final erased = doc.layerPhoto(0)!;
      expect(erased.original.take(erased.encodedLength), source);
      expect(erased.masks, isNotEmpty);
      expect(doc.layerPixel(0, 9, 8), 0);
      expect(doc.layerPixel(0, 6, 8), 0xff1e3c5a);
      expect(doc.layerPixel(1, 9, 8), 0);
      doc.undo();
      expect(doc.layerPhoto(0)!.masks, isEmpty);
      expect(doc.layerPixel(0, 9, 8), 0xff1e3c5a);
      expect(doc.layerPixel(1, 9, 8), 0xfffedcba);
      doc.redo();
      expect(doc.layerPhoto(0)!.masks, isNotEmpty);
      expect(doc.layerPixel(1, 9, 8), 0);
    },
  );

  test(
    'multiple raster layers move their own ARGB through crossings as one reversible edit',
    () {
      final doc = Sketch(width: 256, height: 32);
      put(doc, 0, 9, 0x80648aaf);
      doc.addLayer();
      put(doc, 1, 11, 0xff08040c);
      doc.addLayer();
      put(doc, 2, 10, 0xfe886644);
      doc.toggleLayerSelection(0);
      doc.selection = const Rect.fromLTWH(8, 7, 5, 4);
      final original = doc.snapshotForDisk(), steps = doc.undoCount;
      expect(doc.beginFloatingMove(), true);
      for (final x in [125, -500, 140])
        doc.previewFloatingMove(Offset(x.toDouble(), 0));
      expect(doc.layerPixel(0, 149, 8), 0x80648aaf);
      expect(doc.layerPixel(1, 11, 8), 0xff08040c);
      expect(doc.layerPixel(2, 150, 8), 0xfe886644);
      final during = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(during.layerPixel(0, 9, 8), 0x80648aaf);
      expect(during.layerPixel(2, 150, 8), 0);
      expect(doc.commitFloatingMove(), true);
      expect(doc.undoCount, steps + 1);
      doc.undo();
      expect(
        doc.layerPixel(2, 10, 8),
        original.layers[2].tiles[0]![8 * Sketch.tileSize + 10],
      );
      doc.redo();
      expect(doc.layerPixel(2, 150, 8), 0xfe886644);
      doc.setLayerLocked(0, true);
      final after = doc.undoCount;
      expect(doc.beginFloatingMove(), false);
      expect(doc.undoCount, after);
    },
  );

  test(
    'shift whole editable photo, reveal off-canvas source, retain other cels, and cancel stale renders',
    () async {
      final bytes = img.encodePng(
        img.Image(width: 20, height: 16, numChannels: 4)
          ..clear(img.ColorRgba8(30, 60, 90, 255)),
      );
      final mask = img.encodePng(
        img.Image(width: 256, height: 256, numChannels: 4)
          ..setPixelRgba(6, 8, 0, 0, 0, 255),
      );
      final original = Uint8List.fromList([...bytes, ...mask]);
      final photo = PhotoLayer.fromMetadata({
        'width': 20,
        'height': 16,
        'x': 0,
        'y': 8,
        'scale': 1,
        'angle': 0,
        'stretchX': 1,
        'stretchY': 1,
        'filtered': false,
        'imageBytes': bytes.length,
        'masks': [
          [0, 0, mask.length],
        ],
      }, original);
      final doc = Sketch(width: 32, height: 32);
      expect(await doc.placePhoto(0, photo, importing: true), true);
      doc.addLayer();
      put(doc, 1, 3, 0xfffedcba);
      doc.addFrame(duplicate: true);
      doc.toggleLayerSelection(0);
      doc.selection = const Rect.fromLTWH(2, 7, 4, 3);
      final count = doc.undoCount;
      expect(doc.beginFloatingMove(), true);
      doc.previewFloatingMove(const Offset(16, 0));
      final stale = doc.renderFloatingPhotos();
      doc.cancelFloatingMove();
      expect(await stale, false);
      expect(doc.layerPixel(0, 9, 8), 0xff1e3c5a);
      expect(doc.layerPhoto(0)!.x, 0);
      expect(doc.undoCount, count);
      expect(doc.beginFloatingMove(), true);
      doc.previewFloatingMove(const Offset(16, 0));
      expect(await doc.renderFloatingPhotos(), true);
      expect(doc.layerPixel(0, 6, 8), 0xff1e3c5a);
      expect(doc.layerPixel(0, 25, 8), 0xff1e3c5a);
      expect(doc.layerPixel(0, 12, 8), 0);
      expect(doc.layerPixel(0, 26, 8), 0);
      expect(doc.layerPixel(1, 19, 8), 0xfffedcba);
      final previewSave = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(previewSave.layerPhoto(0)!.x, 0);
      expect(previewSave.layerPixel(1, 3, 8), 0xfffedcba);
      expect(previewSave.layerPixel(0, 25, 8), 0);
      expect(doc.commitFloatingMove(), true);
      expect(doc.undoCount, count + 1);
      final saved = Sketch()..restoreFromDisk(doc.snapshotForDisk());
      expect(saved.layerPhoto(0)!.x, 16);
      expect(saved.layerPhoto(0)!.original, original);
      saved.selectFrame(0);
      expect(saved.layerPhoto(0)!.x, 0);
      expect(saved.layerPixel(1, 3, 8), 0xfffedcba);
      doc.selectFrame(0);
      doc.undo();
      expect(doc.selectedFrame, 1);
      expect(doc.layerPhoto(0)!.x, 0);
      expect(doc.layerPixel(1, 3, 8), 0xfffedcba);
      doc.redo();
      expect(doc.layerPhoto(0)!.x, 16);
      expect(doc.layerPixel(1, 19, 8), 0xfffedcba);
    },
  );

  test(
    'duplicate bundle remaps clipping, filter, colorize and group IDs, maintaining active selection across undo',
    () {
      final doc = Sketch(width: 32, height: 32);
      for (var i = 1; i < 4; i++) doc.addLayer();
      doc.setLayerClip(3, 1);
      doc.setColorizeInputs(3, 0, 1);
      doc.restoreImportedLayerIdentity(3, doc.layerId(3), null, doc.layerId(1));
      doc.groupWithBelow(3);
      doc.toggleLayerSelection(1);
      doc.toggleLayerSelection(2);
      final steps = doc.undoCount;
      expect(doc.duplicateLayer(2), true);
      expect(doc.undoCount, steps + 1);
      expect(doc.selectedLayerCount, 3);
      expect(doc.activeLayer, 6);
      expect(doc.layerClip(6), 4);
      final hints = doc.colorizeInputs(6)!;
      expect(hints.hintsId, doc.layerId(4));
      expect(hints.lineArtId, doc.layerId(0));
      expect(
        doc.snapshotForDisk().layers[6].metadata['filterSourceId'],
        doc.layerId(4),
      );
      expect(doc.layerGroup(6), doc.layerGroup(5));
      expect(doc.layerGroup(6), isNot(doc.layerGroup(3)));
      doc.undo();
      expect(doc.layerCount, 4);
      expect(doc.selectedLayerCount, 3);
      doc.redo();
      expect(doc.selectedLayerCount, 3);
      expect(doc.layerClip(6), 4);
    },
  );

  test(
    'compound pixel transform, cut and erase remain one edit per action',
    () {
      final doc = Sketch(width: 64, height: 32);
      put(doc, 0, 8, 0xff112233);
      doc.addLayer();
      put(doc, 1, 12, 0xffaabbcc);
      doc.toggleLayerSelection(0);
      doc.selectAllPixels();
      doc.previewSelection(
        PixelTransform(
          center: const Offset(16, 8),
          offset: const Offset(10, 0),
        ),
      );
      expect(doc.layerPixel(0, 18, 8), 0xff112233);
      expect(doc.layerPixel(1, 22, 8), 0xffaabbcc);
      doc.cancel();
      expect(doc.layerPixel(0, 8, 8), 0xff112233);
      var n = doc.undoCount;
      expect(doc.copySelectionToLayer(cut: true), true);
      expect(doc.layerCount, 4);
      expect(doc.selectedLayerCount, 2);
      expect(doc.layerPixel(0, 8, 8), 0);
      expect(doc.layerPixel(2, 8, 8), 0xff112233);
      expect(doc.layerPixel(3, 12, 8), 0xffaabbcc);
      expect(doc.undoCount, n + 1);
      doc.undo();
      expect(doc.layerPixel(1, 12, 8), 0xffaabbcc);
      doc.selectAllPixels();
      n = doc.undoCount;
      expect(doc.eraseSelectedPixels(), true);
      expect(doc.layerPixel(0, 8, 8), 0);
      expect(doc.layerPixel(1, 12, 8), 0);
      expect(doc.undoCount, n + 1);
    },
  );

  testWidgets(
    'layer panel exposes a thumbnail toggle and a selected-set duplicate action',
    (tester) async {
      final doc = Sketch(width: 32, height: 32)..addLayer();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDocumentSettings(context, doc, () {}),
                child: const Text('Layers'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Layers'));
      await tester.pumpAndSettle();
      final toggle = find.byTooltip('Add Layer 1 to selection');
      await tester.scrollUntilVisible(toggle.hitTestable(), 160);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final duplicate = find.byTooltip('Duplicate 2 selected layers');
      await tester.ensureVisible(duplicate);
      await tester.tap(duplicate);
      await tester.pumpAndSettle();
      expect(doc.layerCount, 4);
      expect(doc.selectedLayerCount, 2);
    },
  );
}
