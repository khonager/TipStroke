import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/selection_transform_editor.dart';
import 'package:ink_lab/sketch.dart';

import 'support/canvas_snapshot.dart';

const ink = 0xffac3344;
const mark = Rect.fromLTWH(1040, 780, 20, 10);

Sketch fixture() {
  final doc = Sketch(width: 3072, height: 2048);
  final tile = Uint32List(Sketch.tilePixels);
  for (var y = 12; y < 22; y++) {
    tile.fillRange(y * 128 + 16, y * 128 + 36, ink);
  }
  doc.addImportedTiles(0, {6 * doc.columns + 8: tile});
  return doc;
}

void main() {
  testWidgets('Transform leaves an empty Select all alone', (t) async {
    final view = CanvasSnapshot(t);
    await view.open(Sketch(width: 1024, height: 768));
    final doc = view.paper.widget.doc as Sketch;
    await t.tap(find.byKey(const ValueKey('dock-select')));
    await t.pumpAndSettle();
    await t.tap(find.text('Select all'));
    await t.pumpAndSettle();
    final all = doc.region!;
    await t.tap(find.byTooltip('Transform selection'));
    await t.pumpAndSettle();
    expect(find.byType(TransformControls), findsNothing);
    expect(doc.region, same(all));
    expect(doc.undoCount, 0);
    await view.close();
  });

  for (final size in [const Size(360, 780), const Size(1180, 820)]) {
    testWidgets('Select all then Transform fits paint at $size', (t) async {
      final view = CanvasSnapshot(t);
      await view.open(fixture());
      await t.binding.setSurfaceSize(size);
      await t.pumpAndSettle();
      final doc = view.paper.widget.doc as Sketch;
      Future<void> tap(Finder item) async {
        await t.tap(item);
        await t.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('dock-select')));
      await tap(find.text('Select all'));
      final all = doc.region!;
      expect(all.bounds, const Rect.fromLTWH(0, 0, 3072, 2048));
      await tap(find.byTooltip('Transform selection'));
      final tool = t
          .widget<TransformControls>(find.byType(TransformControls))
          .tool;
      await view.waitForSelectionPreview();
      expect(tool.source, mark);
      expect(tool.transform.center, mark.center);
      expect(tool.handles, [
        mark.topLeft,
        mark.topRight,
        mark.bottomLeft,
        mark.bottomRight,
      ]);
      await tap(find.byTooltip('Cancel transform'));
      expect(doc.region, same(all));
      await tap(find.byKey(const ValueKey('dock-tools')));
      await tap(find.text('Transform').last);
      final next = t
          .widget<TransformControls>(find.byType(TransformControls))
          .tool;
      expect(next.source, mark);
      final count = doc.undoCount;
      final gesture = await t.startGesture(view.screen(1050, 785));
      await gesture.moveTo(view.screen(1306, 785));
      await gesture.up();
      await view.waitForSelectionPreview();
      await tap(find.byTooltip('Apply transform'));
      expect(doc.undoCount, count + 1);
      expect(doc.read(1040, 780), 0);
      expect(doc.read(1296, 780), ink);
      expect(doc.selection, mark.shift(const Offset(256, 0)));
      doc.undo();
      expect(doc.region, same(all));
      expect(doc.read(1040, 780), ink);
      doc.redo();
      expect(doc.read(1296, 780), ink);
      await view.close();
    });
  }
}
