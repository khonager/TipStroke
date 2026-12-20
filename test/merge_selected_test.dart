import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

import 'layer_properties_test.dart' show paintPixel;
import 'layers_panel_test.dart' show openLayers;

Sketch stack(int count) {
  final doc = Sketch(width: 128, height: 128);
  for (var i = 1; i < count; i++) {
    doc.addLayer();
  }
  return doc;
}

void main() {
  testWidgets('Merge remains reachable on a narrow phone with large text', (
    t,
  ) async {
    final doc = stack(5)..toggleLayerSelection(0);
    await openLayers(t, doc, const Size(320, 680), textScale: 1.5);
    expect(find.text('Merge').hitTestable(), findsOneWidget);
    await t.tap(find.text('Merge'));
    await t.pumpAndSettle();
    expect(doc.layerCount, 4);
  });

  test('a hidden folder keeps its ink when merged and shown again', () {
    final doc = stack(2)
      ..groupWithBelow(1)
      ..setGroupAppearance(0, visible: false)
      ..selectLayerGroup(0);
    paintPixel(doc, 0, 0xff1144aa);
    expect(doc.mergeSelectedLayers(), true);
    expect(doc.isLayerVisible(0), false);
    doc.setLayerVisible(0, true);
    expect(doc.read(0, 0), 0xff1144aa);
  });

  test('shared paint respects a different clipping mask on each frame', () {
    final doc = stack(3);
    paintPixel(doc, 0, 0xff000000);
    paintPixel(doc, 1, 0xffff1100);
    doc
      ..setTimelineBackground(1, true)
      ..setTimelineBackground(2, true)
      ..setLayerClip(1, 0)
      ..addFrame()
      ..toggleLayerSelection(1);
    expect(doc.mergeSelectedLayers(), true);
    expect(doc.read(0, 0), 0);
    doc.selectFrame(0);
    expect(doc.read(0, 0), 0xffff1100);
  });

  test('an over-budget merge leaves the stack and history alone', () {
    final doc = Sketch(width: 128 * 16, height: 128 * 16)
      ..addLayer()
      ..toggleLayerSelection(0);
    final tile = Uint32List(Sketch.tilePixels)..[0] = 0xff778899;
    doc.addImportedTiles(0, {for (var i = 0; i < 130; i++) i: tile});
    final before = doc.undoCount;
    expect(doc.mergeSelectedLayers, throwsFormatException);
    expect(doc.layerCount, 2);
    expect(doc.selectedLayerCount, 2);
    expect(doc.undoCount, before);
  });

  testWidgets(
    'a collapsed folder swipe adds and removes it, tap selects only the folder',
    (t) async {
      final doc = stack(3)..groupWithBelow(1);
      await openLayers(t, doc, const Size(390, 844), textScale: 1.25);
      await t.tap(find.byTooltip('Collapse group'));
      await t.pumpAndSettle();
      final group = find.byTooltip('Select group');
      Future<void> swipe() async {
        await t.drag(group, const Offset(85, 0));
        await t.pumpAndSettle();
      }

      await swipe();
      expect(doc.selectedLayerCount, 3);
      expect(doc.activeLayer, 2);
      expect(find.text('Layer 1'), findsNothing);
      expect(find.text('Group'), findsOneWidget);
      expect(find.text('Merge'), findsOneWidget);
      await swipe();
      expect(doc.selectedLayerCount, 1);
      expect(doc.activeLayer, 2);
      expect(find.text('Merge'), findsNothing);
      await t.tap(group);
      await t.pumpAndSettle();
      expect(doc.selectedLayerCount, 2);
      await t.tap(find.byTooltip('Merge selected layers'));
      await t.pumpAndSettle();
      expect(doc.layerCount, 2);
      expect(find.text('Layer 1'), findsOneWidget);
      expect(find.text('Layer 3'), findsOneWidget);
      expect(find.byTooltip('Expand group'), findsNothing);
    },
  );
  testWidgets(
    'swiping expanded groups on a tablet preserves earlier selections',
    (t) async {
      final doc = stack(5)
        ..groupWithBelow(1)
        ..groupWithBelow(3);
      await openLayers(t, doc, const Size(1080, 900));
      final group = find.byTooltip('Select group');
      expect(group, findsNWidgets(2));
      for (final header in [group.first, group.last]) {
        await t.drag(header, const Offset(80, 0));
        await t.pumpAndSettle();
      }
      expect(doc.selectedLayerCount, 5);
      await t.tap(find.text('Merge'));
      await t.pumpAndSettle();
      expect(doc.layerCount, 1);
      expect(doc.layerGroup(0), isNull);
    },
  );
  test(
    'merge groups in paint order, bake opacity and restore selection on undo',
    () {
      final doc = stack(4)
        ..groupWithBelow(1)
        ..groupWithBelow(3)
        ..setGroupAppearance(0, opacity: .35)
        ..setGroupAppearance(2, opacity: .65)
        ..setLayerOpacity(1, .4)
        ..setLayerClip(3, 2);
      for (final (i, color) in [
        0xff112233,
        0xff556677,
        0x88aa1133,
        0xff123456,
      ].indexed) {
        paintPixel(doc, i, color);
      }
      doc.toggleLayerGroupSelection(0);
      doc.toggleLayerGroupSelection(2);
      final original = doc.encode(),
          actual = doc.compositeTile(0)![0],
          history = doc.undoCount;
      expect(doc.mergeSelectedLayers(), true);
      expect(doc.undoCount, history + 1);
      expect(doc.layerCount, 1);
      expect(doc.layerGroup(0), isNull);
      expect(doc.read(0, 0), actual);
      expect(doc.selectedLayerCount, 1);
      final merged = doc.encode();
      doc.undo();
      expect(doc.encode(), original);
      expect(doc.activeLayer, 3);
      expect(doc.selectedLayerCount, 4);
      doc.redo();
      expect(doc.encode(), merged);
      expect(doc.selectedLayerCount, 1);
    },
  );
  test(
    'nonadjacent selections leave other layers intact and redirect their clips',
    () {
      final doc = stack(4)
        ..setLayerClip(3, 2)
        ..selectLayer(0)
        ..toggleLayerSelection(2);
      paintPixel(doc, 0, 0xff223344);
      paintPixel(doc, 1, 0xff66aa33);
      paintPixel(doc, 2, 0xffff1100, offset: 1);
      final keep = doc.layerId(1), base = doc.layerId(0);
      expect(doc.mergeSelectedLayers(), true);
      expect(doc.layerId(0), base);
      expect(doc.layerId(1), keep);
      expect(doc.layerClip(2), 0);
      expect(doc.read(0, 0), 0xff223344);
      expect(doc.read(1, 0), 0xffff1100);
      doc.undo();
      expect(doc.layerClip(3), 2);
      expect(doc.isLayerSelected(1), false);
      expect(doc.isLayerSelected(2), true);
    },
  );
  test(
    'partial group leaves a singleton with its original effective appearance',
    () {
      final doc = stack(3)
        ..groupWithBelow(1)
        ..setGroupAppearance(0, opacity: .3)
        ..setLayerOpacity(0, .5)
        ..toggleLayerSelection(1);
      expect(doc.mergeSelectedLayers(), true);
      expect(doc.layerGroup(0), isNull);
      expect(doc.effectiveLayerOpacity(0), .15);
      doc.undo();
      expect(doc.layerOpacity(0), .5);
      expect(doc.groupOpacity(0), .3);
    },
  );
  test('locked selections never partially merge', () {
    final doc = stack(3)
      ..toggleLayerSelection(0)
      ..setLayerLocked(2, true);
    final count = doc.undoCount;
    expect(doc.mergeSelectedLayers(), false);
    expect(doc.undoCount, count);
    expect(doc.layerCount, 3);
  });
  test('merging a group preserves each animation cel even across undo after a frame change', () {
    final doc = stack(2)..groupWithBelow(1);
    paintPixel(doc, 0, 0xff223344);
    doc.addFrame();
    paintPixel(doc, 1, 0xffaa3322);
    doc.selectLayerGroup(1);
    expect(doc.mergeSelectedLayers(), true);
    expect(doc.read(0, 0), 0xffaa3322);
    doc.selectFrame(0);
    expect(doc.read(0, 0), 0xff223344);
    doc.undo();
    expect(doc.layerCount, 2);
    expect(doc.compositeTile(0)![0], 0xff223344);
    doc.redo();
    expect(doc.read(0, 0), 0xff223344);
    doc.selectFrame(1);
    expect(doc.read(0, 0), 0xffaa3322);
  });
}
