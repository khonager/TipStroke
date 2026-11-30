import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test(
    'fill crosses a tile edge, respects selection, and produces a single undo',
    () async {
      final s = Sketch(width: 260, height: 17);
      s.color = 0xff336699;
      s.selection = const Rect.fromLTWH(124, 2, 8, 12);
      expect(await s.fillAt(127, 4), true);
      expect(s.read(124, 2), s.color);
      expect(s.read(131, 13), s.color);
      expect(s.read(132, 13), 0);
      expect(s.read(123, 4), 0);
      expect(s.undoCount, 1);
      s.undo();
      expect(s.read(129, 12), 0);
      s.redo();
      expect(s.read(126, 4), 0xff336699);
    },
  );
  test('connected fill stops at an opaque barrier', () async {
    final s = Sketch(width: 20, height: 20)
      ..tool = DrawingTool.pen
      ..nib = InkNib.direct
      ..size = 3;
    s.start(const Offset(10, 0), 1, 0, 0);
    s.extend(const Offset(10, 20), 1, 0, 0);
    s.finish();
    s.color = 0xffff8844;
    await s.fillAt(1, 10);
    expect(s.read(4, 10), s.color);
    expect(s.read(17, 10), 0);
  });
}
