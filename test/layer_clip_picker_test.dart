import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/layer_thumbnail.dart';

import 'layers_panel_test.dart' show openLayers;

void main() {
  testWidgets('clip uses real rows, respects cycles, cancels and unlinks', (
    t,
  ) async {
    final doc = Sketch()
      ..addLayer()
      ..addLayer()
      ..setLayerClip(1, 2);
    await openLayers(t, doc, const Size(390, 844));
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.byTooltip('Expand settings for Layer 3'));
    final clip = find.byTooltip('Clip to layer');
    await tap(clip);
    expect(find.byType(PopupMenuItem<int>), findsNothing);
    expect(find.byType(LayerArtworkThumbnail), findsNWidgets(3));
    await tap(find.text('Layer 2'));
    expect(doc.layerClip(2), isNull);
    await tap(find.byType(LayerArtworkThumbnail).last);
    expect(doc.layerClip(2), 0);
    expect(doc.activeLayer, 2);
    await tap(clip);
    await tap(find.byTooltip('Cancel clipping'));
    expect(doc.layerClip(2), 0);
    await tap(clip);
    await tap(find.byTooltip('Remove clip'));
    expect(doc.layerClip(2), isNull);
    doc.undo();
    expect(doc.layerClip(2), 0);
  });
  testWidgets(
    'settings keeps its pending edits while choosing an existing row',
    (t) async {
      final doc = Sketch()..addLayer();
      await openLayers(t, doc, const Size(1050, 740));
      await t.tap(find.byTooltip('Active layer settings'));
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'Layer name'),
        'Highlights',
      );
      await t.tap(find.text('Clip to layer'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await t.tap(find.text('Layer 1'));
      await t.pumpAndSettle();
      expect(find.text('Highlights'), findsOneWidget);
      expect(doc.layerClip(1), isNull);
      await t.tap(find.text('Apply'));
      await t.pumpAndSettle();
      expect(doc.layerClip(1), 0);
      expect(doc.layerName(1), 'Highlights');
    },
  );
}
