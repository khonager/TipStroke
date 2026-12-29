import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/editor_chrome.dart' show tipStrokeTheme;

import 'layers_panel_test.dart' show openLayers;

Sketch _largeGroup() {
  // Ordinary, distinct imported buffers. At 256 tiles the uncompressed
  // sources alone exceed the low-memory history limit.
  const side = Sketch.tileSize;
  final doc = Sketch(width: 20 * side, height: 15 * side)
    ..layerMemoryAllowance = 32 << 20
    ..addLayer();
  doc.addImportedTiles(0, {
    for (var key = 0; key < 300; key++)
      key: Uint32List(Sketch.tilePixels)
        ..fillRange(0, Sketch.tilePixels, 0xff003300 + key),
  });
  doc.addImportedTiles(1, {
    for (final key in [0, 150, 299])
      key: Uint32List(Sketch.tilePixels)..[0] = 0x88ff4455,
  });
  doc
    ..groupWithBelow(1)
    ..selectLayerGroup(0)
    ..reportMemoryPressure();
  expect(doc.undoBudgetTiles, lessThan(300));
  expect(doc.selectedLayerCount, 2);
  return doc;
}

Future<void> _finish(WidgetTester t) async {
  final wait = Stopwatch()..start();
  while (find.text('Merging layers').evaluate().isNotEmpty &&
      wait.elapsed < const Duration(seconds: 45)) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 8)),
    );
    await t.pump(const Duration(milliseconds: 20));
  }
  expect(find.text('Merging layers'), findsNothing);
  await t.pumpAndSettle();
  expect(find.byType(AlertDialog), findsNothing);
  expect(t.takeException(), isNull);
}

void main() {
  testWidgets(
    'Layers can cancel and retry a large merge under memory pressure',
    (t) async {
      final doc = _largeGroup();
      final history = doc.undoCount;
      final group = doc.layerGroup(0);
      final originalIds = [doc.layerId(0), doc.layerId(1)];
      final sample = doc.compositeTile(299)![0];
      const x = 19 * Sketch.tileSize, y = 14 * Sketch.tileSize;
      expect(group, isNotNull);
      var edits = 0;
      await openLayers(t, doc, const Size(900, 740), change: () => edits++);
      final merge = find.byTooltip('Merge selected layers');
      Future<void> start() async {
        await t.tap(merge);
        await t.pump();
        await t.pump(const Duration(milliseconds: 12));
        expect(find.text('Merging layers'), findsOneWidget);
        expect(find.text('Cancel').hitTestable(), findsOneWidget);
      }

      await start();
      await t.tap(find.text('Cancel'));
      await _finish(t);
      expect(edits, 0);
      expect([doc.layerId(0), doc.layerId(1)], originalIds);
      expect(doc.layerGroup(0), group);
      expect(doc.layerGroup(1), group);
      expect(doc.selectedLayerCount, 2);
      expect(doc.undoCount, history);
      expect(doc.compositeTile(299)![0], sample);

      await start();
      await _finish(t);
      expect(edits, 1);
      expect(doc.layerCount, 1);
      expect(doc.layerPixel(0, x, y), sample);
      expect(doc.layerPixel(0, x + 1, y), 0xff003300 + 299);
      expect(doc.selectedLayerCount, 1);
      expect(doc.canUndo, isTrue);
      await t.tap(find.byTooltip('Close layers'));
      await t.pumpAndSettle();

      doc.undo();
      expect([doc.layerId(0), doc.layerId(1)], originalIds);
      expect(doc.selectedLayerCount, 2);
      expect(doc.layerGroup(1), group);
      expect(doc.layerPixel(0, x, y), 0xff003300 + 299);
      expect(doc.layerPixel(1, x, y), 0x88ff4455);
      doc.redo();
      expect(doc.layerCount, 1);
      expect(doc.layerPixel(0, x, y), sample);
    },
  );

  testWidgets('Back stops a pending merge without leaving Layers', (t) async {
    final doc = _largeGroup();
    final history = doc.undoCount;
    await openLayers(t, doc, const Size(360, 680), theme: tipStrokeTheme(), textScale: 1.3);
    await t.tap(find.byTooltip('Merge selected layers'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 12));
    expect(find.text('Merging layers'), findsOneWidget);
    await t.binding.handlePopRoute();
    await _finish(t);
    expect(
      find.byTooltip('Merge selected layers').hitTestable(),
      findsOneWidget,
    );
    expect(doc.selectedLayerCount, 2);
    expect(doc.undoCount, history);
    expect(doc.layerPixel(1, 0, 0), 0x88ff4455);
  });
}
