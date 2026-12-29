import 'dart:ui' as ui;

import 'package:ink_lab/paper_preview.dart';

import 'dart:io';
import 'dart:typed_data';

import 'package:ink_lab/native_package.dart';
import 'package:ink_lab/native_package_picker.dart';
import 'package:ink_lab/sketch_store.dart';
import 'package:ink_lab/gallery_resample.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ink_lab/artwork_export.dart';
import 'package:ink_lab/color_tools.dart';
import 'package:ink_lab/main.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

img.Image png(Sketch doc, {bool include = true}) => img.decodePng(
  encodeArtwork((
    document: doc.snapshotForDisk(),
    format: ArtworkFormat.png,
    divisor: 1,
    whitePaper: include,
    quality: null,
  )),
)!;

void main() {
  testWidgets('Repeating shader matches document samples across a tile seam', (
    t,
  ) async {
    await t.runAsync(() async {
      for (final surface in PaperSurface.values) {
        const tint = 0xffd0d0d0;
        final recorder = ui.PictureRecorder();
        paintPaper(
          Canvas(recorder),
          const Rect.fromLTWH(0, 0, 256, 2),
          surface,
          const Color(tint),
        );
        final picture = recorder.endRecording();
        final image = await picture.toImage(256, 2);
        final data = await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        for (int x = 0; x < 256; x++) {
          expect(
            data!.getUint8(x * 4),
            closeTo(surface.pixel(tint, x, 0) & 255, 1),
            reason: '$surface at $x',
          );
          expect(data.getUint8(x * 4 + 3), 255);
        }
        image.dispose();
        picture.dispose();
      }
    });
  });

  testWidgets(
    'Layers uses the ink picker without changing ink or exporting checks',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(Sketch(width: 256, height: 256));
      final Sketch doc = view.paper.widget.doc;
      final dynamic editor = t.state(find.byType(DrawingPage));
      final ArtistColors shelf = editor.colors;
      final ink = doc.color;
      final history = shelf.recent.toList();
      await t.tap(find.bySemanticsIdentifier('editor-layers'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Canvas background'));
      await t.pumpAndSettle();
      expect(find.byType(ArtistColorPanel), findsOneWidget);
      await t.enterText(
        find.widgetWithText(TextField, 'Hex color'),
        '40112233',
      );
      await t.pump();
      expect(doc.displayBackground, 0x40112233);
      final slider = find.byKey(const ValueKey('paper-opacity'));
      await t.ensureVisible(slider);
      await t.pumpAndSettle();
      await t.tapAt(
        t.getTopLeft(slider) + Offset(2, t.getSize(slider).height / 2),
      );
      await t.pumpAndSettle();
      expect(doc.displayBackground >>> 24, 0);
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      expect(doc.undoCount, 1);
      expect(doc.color, ink);
      expect(shelf.recent, history);
      await t.tap(find.byTooltip('Close layers'));
      await t.pumpAndSettle();
      final pixels = await view.pixels();
      final center = view.screen(128, 128);
      final row = {
        for (int i = 0; i < 32; i++)
          pixels(center.dx.round() + i, center.dy.round()),
      };
      expect(row, containsAll([0xeeeeefff, 0xbdbdc2ff]));
      expect(doc.compositePixel(128, 128) >>> 24, 0);
      expect(png(doc).getPixel(128, 128).a, 0);
      await view.close();
    },
  );
  testWidgets(
    'Surface tint, transparent preview, cancel and apply preserve linked ink',
    (t) async {
      final view = CanvasSnapshot(t);
      await view.open(
        Sketch(width: 256, height: 256)
          ..addLinkedColorLayer(0xff112244, name: 'Blue'),
      );
      final Sketch doc = view.paper.widget.doc;
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(find.bySemanticsIdentifier('editor-layers'));
      await tap(find.byTooltip('Canvas background'));
      await tap(find.text('Surfaces'));
      await tap(find.text('Transparent'));
      expect(doc.displayBackground >>> 24, 0);
      await tap(find.text('Smooth paper'));
      expect(doc.displaySurface, PaperSurface.smooth);
      expect(doc.displayBackground >>> 24, 255);
      await tap(find.text('Cancel'));
      expect(doc.paperSurface, PaperSurface.solid);
      expect(doc.undoCount, 0);
      await tap(find.byTooltip('Canvas background'));
      await tap(find.text('Surfaces'));
      await tap(find.text('Linen canvas'));
      await tap(find.text('Tint'));
      await t.enterText(
        find.widgetWithText(TextField, 'Hex color'),
        '80e0d090',
      );
      await t.pumpAndSettle();
      expect(doc.displaySurface, PaperSurface.linen);
      expect(doc.snapshotForCanvasPreview().paperSurface, PaperSurface.linen);
      expect(doc.snapshotForDisk().paperSurface, PaperSurface.solid);
      await tap(find.text('Apply'));
      expect(doc.undoCount, 1);
      expect(doc.layerLinkedColor(1), 0xff112244);
      expect(doc.effectiveBackground, 0x80e0d090);
      expect(doc.paperSurface, PaperSurface.linen);
      doc.undo();
      expect(doc.paperSurface, PaperSurface.solid);
      expect(doc.effectiveBackground, 0xffffffff);
      doc.redo();
      expect(doc.paperSurface, PaperSurface.linen);
      expect(doc.effectiveBackground, 0x80e0d090);
      await tap(find.byTooltip('Close layers'));
      await view.close();
    },
  );
  test('Texture repeats in document space behind opaque ink, blended tiles, thumbnails and PNG', () async {
    final doc = Sketch(width: 256, height: 128);
    final pixels = Uint32List(Sketch.tilePixels)
      ..[0] = 0xffcc1188
      ..[1] = 0x80ff6611;
    doc.addImportedTiles(0, {0: pixels});
    final patterns = <String>{};
    for (final material in PaperSurface.values) {
      doc.setBackground(0xffbebebe, 1, surface: material);
      final out = png(doc);
      expect(out.getPixel(0, 0).r, 204);
      expect(png(doc, include: false).getPixel(130, 0).a, 0);
      final thumb = (await resamplePreview(
        doc.snapshotForDisk(),
        256,
        128,
        null,
      ))!;
      final pattern = <int>[];
      for (int i = 2; i < 48; i++) {
        final sample = doc.compositePixel(i, 0) & 255;
        pattern.add(sample);
        expect(out.getPixel(i, 0).b, sample);
        expect(out.getPixel(i + 128, 0).b, sample);
        expect(thumb[i * 4 + 2], sample);
        expect(thumb[(i + 128) * 4 + 2], sample);
      }
      patterns.add(pattern.join(','));
      for (final mode in LayerBlendMode.values) {
        doc.setLayerBlendMode(0, mode);
        expect(
          doc.compositeTile(0, includeBackground: true)![1],
          doc.compositePixel(1, 0),
          reason: '$mode $material',
        );
      }
      doc.setLayerBlendMode(0, LayerBlendMode.normal);
    }
    expect(patterns.length, 4);
    doc.setBackground(0xffc4c4c4, .5);
    expect(png(doc).getPixel(200, 20).a, 128);
  });
  test('Old solid alpha and new materials round trip in binary, store and native package', () async {
    final dir = await Directory.systemTemp.createTemp('paper');
    addTearDown(() => dir.delete(recursive: true));
    final doc = Sketch(width: 32, height: 32)..setBackground(0x80112233, .5);
    final old = doc.encode();
    doc.setBackground(0xffe6d9cd, .7, surface: PaperSurface.rough);
    final store = SketchStore(File('${dir.path}/paper.sketch'));
    await store.save(doc);
    final reopened = Sketch();
    await store.open(reopened);
    final file = File('${dir.path}/paper.tipstroke');
    writeNativePackages(file, [
      (name: 'Paper', drawing: doc.snapshotForDisk()),
    ]);
    for (final copy in [
      reopened,
      Sketch()..load(doc.encode()),
      (await openNativePackage(file)).single.sketch,
    ]) {
      expect(copy.paperSurface, PaperSurface.rough);
      expect(copy.backgroundAt(7, 8), doc.backgroundAt(7, 8));
      expect(copy.backgroundOpacity, .7);
    }
    reopened.load(old);
    expect(reopened.effectiveBackground, 0x40112233);
    expect(reopened.paperSurface, PaperSurface.solid);
  });
}
