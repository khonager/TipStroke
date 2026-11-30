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
