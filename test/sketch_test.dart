import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test('pen crosses a tile; erasing, undo and redo restore exact pixels', () {
    final s = Sketch()
      ..tool = DrawingTool.pen
      ..size = 16;
    s.start(const Offset(120, 40), 1, 0, 0);
    s.extend(const Offset(140, 40), 1, 0, 0);
    s.finish();
    for (final x in [125, 128, 135]) {
      expect(s.read(x, 40), s.color);
    }
    final ink = s.encode();
    s.tool = DrawingTool.eraser;
    s.start(const Offset(128, 40), 1, 0, 0);
    s.finish();
    expect(s.read(128, 40), 0);
    s.undo();
    expect(s.encode(), ink);
    s.redo();
    expect(s.read(128, 40), 0);
  });
  test(
    'smudge carries pigment into clear paper without adding an ink color',
    () {
      final s = Sketch()
        ..tool = DrawingTool.pen
        ..size = 12;
      s.start(const Offset(55, 50), 1, 0, 0);
      s.finish();
      expect(s.read(68, 50), 0);
      s.tool = DrawingTool.smudge;
      s.size = 22;
      s.start(const Offset(55, 50), 1, 0, 0);
      s.extend(const Offset(82, 50), 1, 0, 0);
      s.finish();
      expect(s.read(68, 50) >>> 24, greaterThan(0));
      expect(s.read(68, 50) & 0xffffff, s.color & 0xffffff);
      s.undo();
      expect(s.read(68, 50), 0);
    },
  );
  test(
    'move is overlap-safe, undoable, constrained and saved independently',
    () {
      final s = Sketch()
        ..tool = DrawingTool.pen
        ..size = 6;
      s.start(const Offset(130, 80), 1, 0, 0);
      s.finish();
      final original = s.encode();
      s.selection = const Rect.fromLTWH(120, 70, 20, 20);
      s.moveSelection(15, 0);
      expect(s.read(130, 80), 0);
      expect(s.read(145, 80), s.color);
      final other = Sketch()..load(s.encode());
      expect(other.read(145, 80), s.color);
      s.undo();
      expect(s.encode(), original);
    },
  );
  test(
    'graphite responds to pressure and tilt and canceled strokes leave no pixels',
    () {
      int painted(double pressure, double tilt) {
        final s = Sketch()..size = 34;
        s.start(const Offset(100, 100), pressure, tilt, 0);
        s.finish();
        return s.tiles.expand((t) => t).where((v) => v != 0).length;
      }

      expect(painted(1, 0), greaterThan(painted(.2, 0)));
      expect(painted(1, .8), greaterThan(painted(1, 0)));
      final s = Sketch();
      s.start(const Offset(50, 50), 1, 0, 0);
      s.cancel();
      expect(s.read(50, 50), 0);
      expect(s.canUndo, false);
    },
  );
}
