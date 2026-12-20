import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

import 'layer_properties_test.dart' show paintPixel;
import 'layers_panel_test.dart' show openLayers;
import 'merge_selected_test.dart' show stack;

void main() {
  testWidgets(
    'delete a collapsed group and extra row together from the footer',
    (t) async {
      final doc = stack(5)
        ..groupWithBelow(1)
        ..toggleLayerGroupSelection(0);
      final original = doc.encode(), history = doc.undoCount;
      await openLayers(t, doc, const Size(390, 844));
      await t.tap(find.byTooltip('Collapse group'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Delete 3 selected layers'));
      await t.pumpAndSettle();
      expect(doc.layerCount, 2);
      expect(List.generate(2, doc.layerName), ['Layer 3', 'Layer 4']);
      expect(doc.undoCount, history + 1);
      expect(doc.selectedLayerCount, 1);
      expect(find.byTooltip('Delete active layer'), findsOneWidget);
      doc.undo();
      expect(doc.encode(), original);
      expect(doc.selectedLayerCount, 3);
      doc.redo();
      expect(doc.layerCount, 2);
    },
  );
  test(
    'deleting every member of the only folder leaves one new blank layer',
    () {
      final doc = stack(2)
        ..groupWithBelow(1)
        ..selectLayerGroup(0);
      paintPixel(doc, 0, 0xff1144aa);
      final ids = List.generate(2, doc.layerId);
      expect(doc.deleteLayer(0), true);
      expect(doc.layerCount, 1);
      expect(ids.contains(doc.layerId(0)), false);
      expect(doc.read(0, 0), 0);
      expect(doc.deleteLayer(0), false);
      doc.undo();
      expect(doc.selectedLayerCount, 2);
      expect(doc.layerGroup(1), isNotNull);
      expect(doc.compositeTile(0)![0], 0xff1144aa);
    },
  );
  test(
    'locks block the entire selection and an unselected delete stays local',
    () {
      final doc = stack(4)
        ..toggleLayerSelection(0)
        ..setLayerLocked(0, true);
      final history = doc.undoCount;
      expect(doc.canDeleteLayer(3), false);
      expect(doc.deleteLayer(3), false);
      expect(doc.undoCount, history);
      expect(doc.deleteLayer(1), true);
      expect(doc.selectedLayerCount, 2);
      expect(doc.layerCount, 3);
    },
  );
  test(
    'undo restores clipped and grouped layers on the current animation frame',
    () {
      final doc = stack(4)
        ..groupWithBelow(1)
        ..setGroupAppearance(0, opacity: .5)
        ..setLayerClip(2, 3);
      paintPixel(doc, 3, 0xff334455);
      doc.addFrame();
      paintPixel(doc, 3, 0xffaabbcc);
      doc.toggleLayerSelection(1);
      expect(doc.deleteLayer(3), true);
      expect(doc.layerClip(1), isNull);
      expect(doc.layerGroup(0), isNull);
      expect(doc.effectiveLayerOpacity(0), .5);
      doc.selectFrame(0);
      doc.undo();
      expect(doc.read(0, 0), 0xff334455);
      expect(doc.layerClip(2), 3);
      expect(doc.groupOpacity(0), .5);
      doc.selectFrame(1);
      expect(doc.read(0, 0), 0xffaabbcc);
    },
  );
}
