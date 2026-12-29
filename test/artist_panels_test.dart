import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/color_tools.dart';
import 'package:ink_lab/document_settings.dart';
import 'package:ink_lab/drawing_palette.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/selection_geometry.dart';

void main() {
  test(
    'saved palettes migrate from Classic and retain selection and limits',
    () async {
      final dir = Directory.systemTemp.createTempSync('artist-colors');
      addTearDown(() => dir.deleteSync(recursive: true));
      await File('${dir.path}/colors.json').writeAsString(
        '{"mode":"Classic","palette":[4278190080,2147483648],"drawingCount":8}',
      );
      final shelf = ArtistColors();
      await shelf.load(dir);
      expect(shelf.mode, 'Values');
      expect(shelf.palette, [0xff000000, 0x80000000]);
      shelf.setDrawingCount(15);
      shelf.addPalette('Rain');
      shelf.toggle(0xff002244);
      await shelf.flush();
      final restored = ArtistColors();
      await restored.load(dir);
      expect(restored.drawingCount, 10);
      expect(restored.palette, [0xff002244]);
      expect(restored.palettes[1].name, 'Rain');
      restored.removePalette(1);
      expect(restored.palette, [0xff000000, 0x80000000]);
      restored.setDrawingCount(0);
      await restored.flush();
      await shelf.load(dir);
      expect(shelf.drawingCount, 1);
    },
  );

  testWidgets('one through ten average colors resample immediately', (t) async {
    final doc = Sketch(width: 10, height: 1)
      ..addImportedTiles(0, {
        0: Uint32List.fromList(
          List.generate(
            Sketch.tilePixels,
            (x) => x < 10 ? 0xff000000 + x * 0x110000 : 0,
          ),
        ),
      });
    expect(drawingPalette(doc, 1), [0xff4d0000]);
    final shelf = ArtistColors()..setDrawingCount(1);
    final counts = <int>[];
    List<int> sample(int n) {
      final colors = drawingPalette(doc, n);
      counts.add(colors.length);
      return colors;
    }

    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => chooseArtistColor(
                context,
                0xff556677,
                shelf,
                drawn: sample(1),
                sampleDrawing: sample,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    final plus = find.byWidgetPredicate(
      (w) => w is IconButton && w.tooltip == 'More average colors',
    );
    final minus = find.byWidgetPredicate(
      (w) => w is IconButton && w.tooltip == 'Fewer average colors',
    );
    expect(t.widget<IconButton>(minus).onPressed, isNull);
    for (int n = 2; n <= 10; n++) {
      await t.ensureVisible(plus);
      await t.pumpAndSettle();
      final target = t.getCenter(minus);
      await t.tap(plus);
      await t.pump(const Duration(milliseconds: 16));
      expect(t.getCenter(minus), target, reason: 'Moving the pointer must not be required at $n');
      await t.pumpAndSettle();
      expect(shelf.drawingCount, n);
    }
    expect(t.widget<IconButton>(plus).onPressed, isNull);
    await t.tap(minus);
    await t.pumpAndSettle();
    expect(counts, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 9]);
  });

  test(
    'position follows stacking while IDs and artist names follow the art',
    () {
      final doc = Sketch()
        ..addLayer()
        ..addLayer()
        ..addLayer()
        ..addLayer();
      doc.selectLayer(2);
      doc.renameLayer(2, 'Ink');
      final id = doc.layerId(2);
      expect(doc.layerPosition, '三 / 五');
      doc.moveLayer(2, 0);
      expect(doc.layerPosition, '一 / 五');
      expect(doc.layerId(0), id);
      expect(doc.layerName(0), 'Ink');
      doc.undo();
      expect(doc.layerPosition, '三 / 五');
      expect(layerNumber(10), '十');
      expect(layerNumber(64), '六十四');
    },
  );

  test('paint selection respects holes, fill and invert preserve locked alpha, copy stays independent', () {
    final doc = Sketch(width: 129, height: 8)
      ..addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)
          ..[0] = 0x80112233
          ..[2] = 0xffffffff,
        1: Uint32List(Sketch.tilePixels)..[0] = 0xff446688,
      });
    expect(doc.selectLayerPixels(0), isTrue);
    expect(doc.region!.contains(0, 0), isTrue);
    expect(doc.region!.contains(1, 0), isFalse);
    expect(doc.region!.contains(2, 0), isTrue);
    expect(doc.region!.contains(128, 0), isTrue);
    final moved = doc.region!.transformed(
      PixelTransform(center: Offset.zero, offset: const Offset(3, 0)),
      const Rect.fromLTWH(0, 0, 129, 8),
    );
    expect(moved.contains(3, 0), isTrue);
    expect(moved.contains(4, 0), isFalse);
    expect(moved.contains(5, 0), isTrue);
    final back = moved.transformed(
      PixelTransform(center: Offset.zero, offset: const Offset(-3, 0)),
      const Rect.fromLTWH(0, 0, 129, 8),
    );
    expect(back.contains(128, 0), isFalse);
    expect(doc.copyPaint(0), isTrue);
    expect(doc.recolorPaint(invert: true), isTrue);
    expect(doc.layerPixel(0, 0, 0), 0x80eeddcc);
    doc.undo();
    expect(doc.layerPixel(0, 0, 0), 0x80112233);
    doc.setAlphaLocked(0, true);
    doc.color = 0xffff0000;
    expect(doc.recolorPaint(invert: false), isTrue);
    expect(doc.layerPixel(0, 0, 0), 0x80ff0000);
    expect(doc.layerPixel(0, 1, 0), 0);
    expect(doc.pastePaint(), isTrue);
    expect(doc.layerPixel(1, 0, 0), 0x80112233);
    expect(doc.recolorPaint(invert: false), isTrue);
    expect(doc.layerPixel(1, 128, 7), 0xffff0000);
    doc.undo();
    expect(doc.layerPixel(1, 128, 7), 0);
  });

  test('mask can hide paint, undo and survive save and reopen', () {
    final doc = Sketch(width: 256, height: 128)..color = 0xff994400;
    expect(doc.recolorPaint(invert: false), isTrue);
    expect(doc.addCoverageMask(), isTrue);
    expect(doc.layerClip(0), 1);
    expect(doc.compositePixel(0, 0, includeBackground: false), doc.color);
    doc.undo();
    expect(doc.layerClip(0), isNull);
    doc.redo();
    expect(doc.layerClip(0), 1);
    final restored = Sketch()..load(doc.encode());
    expect(restored.layerClip(0), 1);
    expect(restored.compositePixel(0, 0, includeBackground: false), doc.color);
    restored.selectLayer(1);
    restored.clear();
    expect(restored.compositePixel(0, 0, includeBackground: false), 0);
    restored.undo();
    expect(restored.compositePixel(0, 0, includeBackground: false), doc.color);
  });

  testWidgets('holding a row without dragging opens named actions', (t) async {
    final doc = Sketch();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showLayersPanel(context, doc, () {}),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.longPress(find.text('一'));
    await t.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);
    await t.ensureVisible(find.text('Fill layer'));
    await t.pumpAndSettle();
    await t.tap(find.text('Fill layer'));
    await t.pumpAndSettle();
    expect(doc.layerPixel(0, 0, 0), doc.color);
  });
}
