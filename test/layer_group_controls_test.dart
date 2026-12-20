import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

import 'layers_panel_test.dart' show openLayers;

void main() {
  testWidgets('collapsed folders drag as a block and expand in place', (
    t,
  ) async {
    final doc = Sketch()
      ..addLayer()
      ..addLayer()
      ..groupWithBelow(1)
      ..setGroupAppearance(0, opacity: .45);
    await openLayers(t, doc, const Size(1050, 740));
    await t.tap(find.byTooltip('Collapse group'));
    await t.pumpAndSettle();
    expect(find.text('Layer 1'), findsNothing);
    final before = doc.undoCount;
    final drag = await t.startGesture(
      t.getCenter(find.byTooltip('Select group')),
    );
    await t.pump(const Duration(milliseconds: 550));
    await drag.moveTo(t.getTopLeft(find.text('Layer 3')));
    await t.pump();
    expect(find.byKey(const ValueKey('layer-insertion-line')), findsOneWidget);
    await drag.up();
    await t.pumpAndSettle();
    expect(List.generate(3, doc.layerName), ['Layer 3', 'Layer 1', 'Layer 2']);
    expect(doc.groupOpacity(2), .45);
    expect(doc.undoCount, before + 1);
    await t.tap(find.byTooltip('Expand group'));
    await t.pumpAndSettle();
    expect(find.text('Layer 1'), findsOneWidget);
    doc.undo();
    expect(doc.layerName(0), 'Layer 1');
  });

  testWidgets(
    'insertion line inside an expanded group places a layer between members',
    (t) async {
      final doc = Sketch()
        ..addLayer()
        ..addLayer()
        ..groupWithBelow(1);
      await openLayers(t, doc, const Size(1050, 740));
      final drag = await t.startGesture(t.getCenter(find.text('Layer 3')));
      await t.pump(const Duration(milliseconds: 550));
      await drag.moveTo(
        t.getCenter(find.text('Layer 1')) - const Offset(0, 17),
      );
      await t.pump();
      expect(
        find.byKey(const ValueKey('layer-insertion-line')),
        findsOneWidget,
      );
      await drag.up();
      await t.pumpAndSettle();
      expect(List.generate(3, doc.layerName), [
        'Layer 1',
        'Layer 3',
        'Layer 2',
      ]);
      expect(doc.layerGroup(1), doc.layerGroup(2));
      expect(doc.layerGroup(1), isNotNull);
    },
  );

  test(
    'duplicated groups have independent controls and new members inherit them',
    () {
      final doc = Sketch()
        ..addLayer()
        ..groupWithBelow(1)
        ..setGroupAppearance(0, opacity: .6)
        ..selectLayerGroup(1)
        ..duplicateLayer(1);
      expect(doc.layerGroup(2), isNot(doc.layerGroup(0)));
      expect(doc.groupOpacity(3), .6);
      doc.setGroupAppearance(2, opacity: .2);
      expect(doc.groupOpacity(3), .2);
      expect(doc.groupOpacity(0), .6);
      doc.addLayer();
      expect(doc.groupOpacity(doc.activeLayer), .2);
    },
  );

  test(
    'dropping into a faded group previews the change without moving rows',
    () {
      final doc = Sketch(width: 128, height: 128)
        ..addLayer()
        ..addLayer()
        ..groupWithBelow(1)
        ..setGroupAppearance(0, opacity: .4);
      doc.addImportedTiles(2, {
        0: Uint32List(Sketch.tilePixels)..[0] = 0xff0000ff,
      });
      final before = doc.encode();
      expect(doc.previewLayerDrop(2, 1, above: true, group: true), isTrue);
      expect(doc.compositeTile(0, showAppearancePreview: true)![0] >>> 24, 102);
      expect(
        doc.snapshotForCanvasPreview().layers.last.metadata['opacity'],
        .4,
      );
      expect(doc.encode(), before);
      doc.clearLayerDropPreview();
      expect(doc.compositeTile(0, showAppearancePreview: true)![0] >>> 24, 255);
    },
  );

  test('grouping a scattered selection keeps order and restores old groups on undo', () {
    final doc = Sketch()
      ..addLayer()
      ..addLayer()
      ..addLayer()
      ..groupWithBelow(1)
      ..setGroupAppearance(0, opacity: .4)
      ..selectLayer(0)
      ..toggleLayerSelection(3);
    final before = doc.encode();
    final steps = doc.undoCount;
    expect(doc.groupSelectedLayers(), isTrue);
    expect(doc.undoCount, steps + 1);
    expect(List.generate(4, doc.layerName), [
      'Layer 2',
      'Layer 3',
      'Layer 1',
      'Layer 4',
    ]);
    expect(doc.layerGroup(0), isNull);
    expect(doc.layerGroup(2), isNotNull);
    expect(doc.layerGroup(3), doc.layerGroup(2));
    expect(doc.activeLayer, 2);
    expect(doc.canGroupSelection, isFalse);
    doc.undo();
    expect(doc.encode(), before);
    doc.redo();
    expect(doc.layerGroup(3), doc.layerGroup(2));
  });

  test('group appearance scales each member, survives reload and keeps drafts out of saves', () {
    final doc = Sketch(width: 128, height: 128);
    doc.addImportedTiles(0, {
      0: Uint32List(Sketch.tilePixels)..[0] = 0xffff0000,
    });
    doc.addLayer();
    doc.addImportedTiles(1, {
      0: Uint32List(Sketch.tilePixels)..[1] = 0xff0000ff,
    });
    doc.setLayerOpacity(0, .5);
    doc.groupWithBelow(1);
    final before = doc.encode();
    doc.previewGroupOpacity(1, .5);
    final preview = doc.compositeTile(0, showAppearancePreview: true)!;
    expect(preview[0] >>> 24, 64);
    expect(preview[1] >>> 24, 128);
    expect(doc.encode(), before);
    expect(doc.compositeTile(0)![1] >>> 24, 255);
    doc.clearLayerAppearancePreview();
    doc.setGroupAppearance(0, opacity: .5);
    expect(doc.compositeTile(0), preview);
    expect(doc.compositePixel(0, 0, includeBackground: false), preview[0]);
    doc.previewLayerAppearance(0, .8, LayerBlendMode.normal);
    expect(doc.compositeTile(0, showAppearancePreview: true)![0] >>> 24, 102);
    doc.clearLayerAppearancePreview();
    doc.setLayerVisible(0, false);
    doc.setGroupAppearance(1, visible: false);
    expect(doc.activeLayerVisible, isFalse);
    expect(doc.snapshotForDisk().layers.last.metadata['visible'], false);
    for (final restored in [
      Sketch()..load(doc.encode()),
      Sketch()..restoreFromDisk(doc.snapshotForDisk()),
    ]) {
      expect(restored.isGroupVisible(0), false);
      expect(restored.layerOpacity(0), .5);
      expect(restored.groupOpacity(0), .5);
      restored.setGroupAppearance(0, visible: true);
      expect(restored.compositeTile(0)![0], 0);
      expect(restored.compositeTile(0)![1] >>> 24, 128);
      restored.undo();
      expect(restored.isGroupVisible(1), false);
      restored.redo();
      restored.ungroup(1);
      expect(restored.effectiveLayerOpacity(1), 1);
      restored.undo();
      expect(restored.effectiveLayerOpacity(1), .5);
    }
  });

  testWidgets('group selection, hide and fade from a phone', (t) async {
    final doc = Sketch()..addLayer();
    await openLayers(t, doc, const Size(390, 844), textScale: 1.25);
    await t.longPress(find.text('Layer 1'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Group selected layers'));
    await t.pumpAndSettle();
    expect(doc.layerGroup(0), isNotNull);
    await t.tap(find.byTooltip('Hide group'));
    await t.pumpAndSettle();
    expect(doc.isGroupVisible(0), false);
    await t.tap(find.byTooltip('Show group'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Group opacity'));
    await t.pumpAndSettle();
    final slider = find.byType(Slider);
    final steps = doc.undoCount;
    final gesture = await t.startGesture(t.getCenter(slider));
    await gesture.moveBy(const Offset(-24, 0));
    await t.pump();
    expect(find.byTooltip('Close layers').hitTestable(), findsNothing);
    expect(doc.undoCount, steps);
    await gesture.up();
    await t.pumpAndSettle();
    expect(doc.groupOpacity(0), inExclusiveRange(0, 1));
    expect(doc.layerOpacity(0), 1);
    expect(doc.undoCount, steps + 1);
    expect(find.byTooltip('Close layers').hitTestable(), findsOneWidget);
  });

  for (final heading in [true, false]) {
    testWidgets(
      'drop onto an existing group ${heading ? "heading" : "member name"}',
      (t) async {
        final doc = Sketch()
          ..addLayer()
          ..addLayer()
          ..groupWithBelow(1)
          ..setGroupAppearance(0, opacity: .4);
        await openLayers(t, doc, const Size(1050, 740));
        final drag = await t.startGesture(t.getCenter(find.text('Layer 3')));
        await t.pump(const Duration(milliseconds: 550));
        await drag.moveTo(
          t.getCenter(
            heading ? find.byTooltip('Select group') : find.text('Layer 1'),
          ),
        );
        await t.pump();
        expect(
          find.byKey(const ValueKey('layer-group-target')),
          findsOneWidget,
        );
        await drag.up();
        await t.pumpAndSettle();
        expect(doc.layerGroup(2), doc.layerGroup(0));
        expect(doc.effectiveLayerOpacity(2), .4);
        doc.undo();
        expect(doc.layerGroup(2), isNull);
      },
    );
  }
}
