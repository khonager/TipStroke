import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

import 'layer_properties_test.dart' show paintPixel;
import 'layers_panel_test.dart' show openLayers;
import 'merge_selected_test.dart' show stack;

List<String> order(Sketch doc) => List.generate(doc.layerCount, doc.layerId);

void main() {
  testWidgets(
    'a scattered selection can move to an already selected top edge',
    (t) async {
      final doc = stack(4)..toggleLayerSelection(0);
      await openLayers(t, doc, const Size(1050, 900));
      final drag = await t.startGesture(t.getCenter(find.text('Layer 1')));
      await t.pump(const Duration(milliseconds: 550));
      await drag.moveTo(t.getTopLeft(find.text('Layer 4')));
      await t.pump();
      await drag.up();
      await t.pumpAndSettle();
      expect(order(doc), ['2', '3', '1', '4']);
    },
  );

  testWidgets(
    'dragging a secondary selection lifts all selected rows with one preview and undo',
    (t) async {
      final doc = stack(4)
        ..selectLayer(0)
        ..toggleLayerSelection(2);
      paintPixel(doc, 0, 0xff882233);
      paintPixel(doc, 2, 0xff33bb22);
      paintPixel(doc, 3, 0xff1122cc);
      final original = doc.encode(), history = doc.undoCount;
      await openLayers(t, doc, const Size(1050, 900));
      final drag = await t.startGesture(t.getCenter(find.text('Layer 3')));
      await t.pump(const Duration(milliseconds: 550));
      await drag.moveTo(t.getTopLeft(find.text('Layer 4')));
      await t.pump();
      expect(find.text('2 layers'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('layer-insertion-line')),
        findsOneWidget,
      );
      expect(doc.compositeTile(0, showAppearancePreview: true)![0], 0xff33bb22);
      expect(doc.encode(), original);
      await drag.up();
      await t.pumpAndSettle();
      expect(order(doc), ['2', '4', '1', '3']);
      expect(doc.activeLayer, 2);
      expect(doc.isLayerSelected(3), true);
      expect(doc.undoCount, history + 1);
      doc.undo();
      expect(doc.encode(), original);
      doc.redo();
      expect(order(doc), ['2', '4', '1', '3']);
    },
  );
  testWidgets('a collapsed selected heading carries another selected layer', (
    t,
  ) async {
    final doc = stack(4)
      ..groupWithBelow(1)
      ..setGroupAppearance(0, opacity: .35)
      ..toggleLayerGroupSelection(0);
    await openLayers(t, doc, const Size(390, 844));
    await t.tap(find.byTooltip('Collapse group'));
    await t.pumpAndSettle();
    final drag = await t.startGesture(
      t.getCenter(find.byTooltip('Select group')),
    );
    await t.pump(const Duration(milliseconds: 550));
    await drag.moveTo(t.getTopLeft(find.text('Layer 3')));
    await t.pump();
    expect(find.text('3 layers'), findsOneWidget);
    await drag.up();
    await t.pumpAndSettle();
    expect(order(doc), ['3', '1', '2', '4']);
    expect(doc.groupOpacity(1), .35);
    expect(doc.layerGroup(3), null);
    expect(doc.selectedLayerCount, 3);
    expect(find.byTooltip('Expand group'), findsOneWidget);
  });
  test(
    'selected layers can join a folder together and undo restores membership',
    () {
      final doc = stack(5)
        ..groupWithBelow(1)
        ..toggleLayerSelection(2);
      final before = doc.encode();
      expect(doc.dropLayer(2, 1, above: true, group: true, inside: true), true);
      expect(order(doc), ['1', '2', '3', '5', '4']);
      expect(doc.layerGroup(2), doc.layerGroup(0));
      expect(doc.layerGroup(3), doc.layerGroup(0));
      expect(doc.layerGroup(4), null);
      doc.undo();
      expect(doc.encode(), before);
    },
  );
  test('dragging a member of two selected folders keeps them separate', () {
    final doc = stack(6)
      ..groupWithBelow(1)
      ..groupWithBelow(4)
      ..selectLayerGroup(0)
      ..toggleLayerGroupSelection(3);
    final before = doc.encode();
    expect(doc.dropLayer(1, 5, above: true, group: true), false);
    expect(doc.dropLayer(1, 5, above: true, group: false), true);
    expect(order(doc), ['3', '6', '1', '2', '4', '5']);
    expect(doc.layerGroup(2), doc.layerGroup(3));
    expect(doc.layerGroup(4), doc.layerGroup(5));
    expect(doc.layerGroup(2), isNot(doc.layerGroup(4)));
    expect(doc.selectedLayerCount, 4);
    doc.undo();
    expect(doc.encode(), before);
  });
  test(
    'a cancelled preview and a drop on the selection leave history untouched',
    () {
      final doc = stack(4)..toggleLayerSelection(1);
      final history = doc.undoCount, before = doc.encode();
      expect(doc.previewLayerDrop(1, 0, above: false, group: false), true);
      expect(doc.clearLayerDropPreview(), true);
      expect(doc.dropLayer(1, 3, above: true, group: false), false);
      expect(doc.undoCount, history);
      expect(doc.encode(), before);
      expect(doc.dropLayer(2, 0, above: false, group: false), true);
      expect(order(doc), ['3', '1', '2', '4']);
    },
  );
}
