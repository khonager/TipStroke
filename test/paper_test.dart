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
}
