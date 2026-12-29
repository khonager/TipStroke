import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';
import 'package:ink_lab/selection_geometry.dart';

void main() {
  Sketch fixture() => Sketch(width: 160, height: 160)
    ..tool = DrawingTool.pen
    ..nib = InkNib.direct
    ..size = 3;
  void dot(Sketch s, int x, int y, int color) {
    s.color = color;
    s.start(Offset(x + .5, y + .5), 1, 0, 0);
    s.finish();
  }

  test(
    'disconnected regions and holes retain their shape when moved and restored',
    () {
      final s = fixture();
      PixelSelection box(double x, double y, double w, double h) =>
          PixelSelection.rectangle(Rect.fromLTWH(x, y, w, h));
      for (final (x, y) in [(12, 12), (21, 21), (100, 12), (60, 12)]) {
        dot(s, x, y, 0xff8844cc);
      }
      s.applySelection(box(5, 5, 30, 30), SelectionOperation.replace);
      s.applySelection(
        PixelSelection.ellipse(const Rect.fromLTWH(90, 5, 22, 18)),
        SelectionOperation.add,
      );
      s.applySelection(box(19, 19, 6, 6), SelectionOperation.subtract);
      final selected = s.region!;
      expect(
        [
          selected.contains(12, 12),
          selected.contains(21, 21),
          selected.contains(100, 12),
          selected.contains(60, 12),
        ],
        [true, false, true, false],
      );
      final clipped = selected.combined(
        box(0, 0, 50, 50),
        SelectionOperation.intersect,
      );
      expect(clipped.contains(12, 12), true);
      expect(clipped.contains(21, 21), false);
      expect(clipped.contains(100, 12), false);
      expect(clipped.path.contains(const Offset(21.5, 21.5)), false);
      expect(s.moveSelection(0, 32), true);
      expect(s.read(12, 44), 0xff8844cc);
      expect(s.read(21, 21), 0xff8844cc);
      expect(s.read(60, 12), 0xff8844cc);
      expect(s.read(100, 44), 0xff8844cc);
      expect(s.selectionContains(21, 53), false);
      final moved = s.region;
      s.region = null;
      s.addLayer();
      s.restoreSelection();
      expect(s.region, same(moved));
      s.invertSelection();
      expect(s.selectionContains(12, 44), false);
      expect(s.selectionContains(21, 53), true);
      s.resizeCanvas(120, 120);
      expect(s.canRestoreSelection, false);
    },
  );

  test(
    'copy, cut and erase isolated selected pixels stay sparse and undo in one step',
    () {
      final s = fixture();
      for (final x in [9, 70, 139]) {
        dot(s, x, 10, 0xff0044cc);
      }
      s.applySelection(
        PixelSelection.rectangle(const Rect.fromLTWH(4, 4, 12, 12)),
        SelectionOperation.replace,
      );
      s.applySelection(
        PixelSelection.rectangle(const Rect.fromLTWH(135, 4, 12, 12)),
        SelectionOperation.add,
      );
      final n = s.undoCount;
      expect(s.copySelectionToLayer(cut: true), true);
      expect(s.undoCount, n + 1);
      expect(s.read(9, 10), 0xff0044cc);
      expect(s.read(70, 10), 0);
      expect(s.read(139, 10), 0xff0044cc);
      s.selectLayer(0);
      expect(s.read(9, 10), 0);
      expect(s.read(70, 10), 0xff0044cc);
      s.undo();
      expect(s.layerCount, 1);
      expect(s.read(139, 10), 0xff0044cc);
      s.restoreSelection();
      expect(s.copySelectionToLayer(), true);
      s.selectLayer(0);
      expect(s.read(9, 10), 0xff0044cc);
      s.restoreSelection();
      expect(s.eraseSelectedPixels(), true);
      expect(s.read(70, 10), 0xff0044cc);
      expect(s.read(139, 10), 0);
      s.undo();
      expect(s.read(139, 10), 0xff0044cc);
    },
  );

  test(
    'even-odd freehand selection masks pen and erase strokes outside the polygon',
    () {
      final s = fixture();
      s.region = PixelSelection.polygon(const [
        Offset(5, 5),
        Offset(40, 5),
        Offset(5, 40),
      ], const Rect.fromLTWH(0, 0, 160, 160));
      dot(s, 10, 10, 0xff112233);
      dot(s, 30, 30, 0xff112233);
      expect(s.read(10, 10), 0xff112233);
      expect(s.read(30, 30), 0);
      s.tool = DrawingTool.eraser;
      s.start(const Offset(10.5, 10.5), 1, 0, 0);
      s.finish();
      expect(s.read(10, 10), 0);
    },
  );
  test('flip preview is reversible and commit creates one history entry', () {
    final s = fixture();
    dot(s, 119, 40, 0xffff0000);
    dot(s, 137, 40, 0xff00ff00);
    s.selection = const Rect.fromLTWH(115, 35, 28, 12);
    final region = s.region!;
    final original = s.encode();
    final n = s.undoCount;
    final transform = PixelTransform(center: region.bounds.center, flipX: true);
    s.previewSelection(transform);
    expect(s.read(138, 40), 0xffff0000);
    expect(s.read(120, 40), 0xff00ff00);
    expect(s.undoCount, n);
    s.cancel();
    expect(s.encode(), original);
    s.previewSelection(transform);
    expect(s.commitSelectionPreview(), true);
    expect(s.undoCount, n + 1);
    s.undo();
    expect(s.encode(), original);
    s.redo();
    expect(s.read(138, 40), 0xffff0000);
  });
  test(
    'repeated rotation and scaling previews sample the original pixels, including cross-tile strokes',
    () {
      final s = fixture();
      dot(s, 125, 43, 0xffff0000);
      s.region = PixelSelection.polygon(const [
        Offset(120, 40),
        Offset(142, 40),
        Offset(120, 60),
      ], const Rect.fromLTWH(0, 0, 160, 160));
      final center = s.selection!.center;
      s.previewSelection(PixelTransform(center: center, turns: 2));
      s.previewSelection(PixelTransform(center: center, scale: 2));
      expect(s.read(120, 37), 0xffff0000);
      expect(s.commitSelectionPreview(), true);
      expect(s.selectionContains(120, 37), true);
      expect(s.selectionContains(147, 61), false);
    },
  );
}
