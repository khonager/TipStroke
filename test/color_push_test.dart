import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

Future<Sketch> painted(
  Rect rect, {
  int ink = 0xff0000ff,
  int width = 512,
  int height = 512,
}) async {
  final s = Sketch(width: width, height: height)
    ..color = ink
    ..selection = rect;
  await s.fillAt(rect.left.floor(), rect.top.floor());
  s.selection = null;
  s.resetHistory();
  return s;
}

void main() {
  test(
    'native blue patch pushes across tile seams and undoes as one gesture',
    () async {
      final s = await painted(const Rect.fromLTRB(230, 230, 256, 281));
      expect(s.beginColorPush(const Offset(250, 255)), true);
      expect(
        s.updateColorPush(const Offset(262, 255), diameter: 60, strength: 1),
        true,
      );
      expect(s.read(260, 255) >>> 24, greaterThan(200));
      expect(s.read(230, 230), 0xff0000ff);
      expect(
        s.updateColorPush(const Offset(266, 255), diameter: 60, strength: 1),
        true,
      );
      expect(s.finish(), true);
      final after = s.read(264, 255);
      expect(after >>> 24, greaterThan(200));
      expect(s.undoCount, 1);
      s.undo();
      expect(s.read(264, 255), 0);
      expect(s.read(255, 255), 0xff0000ff);
      s.redo();
      expect(s.read(264, 255), after);
    },
  );

  test(
    'selection clips destinations and cancellation restores reached tiles',
    () async {
      final s = await painted(const Rect.fromLTRB(230, 230, 256, 281));
      s.selection = const Rect.fromLTRB(256, 0, 512, 512);
      s.beginColorPush(const Offset(250, 255));
      s.updateColorPush(const Offset(262, 255), diameter: 60, strength: 1);
      expect(s.read(260, 255) >>> 24, greaterThan(200));
      expect(s.read(255, 255), 0xff0000ff);
      s.cancel();
      expect(s.read(260, 255), 0);
      expect(s.read(255, 255), 0xff0000ff);
      expect(s.canUndo, false);
      s.selection = const Rect.fromLTRB(0, 0, 256, 512);
      s.beginColorPush(const Offset(250, 255));
      s.updateColorPush(const Offset(262, 255), diameter: 60, strength: 1);
      expect(s.read(260, 255), 0);
      s.cancel();
    },
  );

  test(
    'half-pixel interpolation preserves chroma at a transparent edge',
    () async {
      final s = await painted(
        const Rect.fromLTWH(6, 6, 1, 1),
        ink: 0xffff0000,
        width: 16,
        height: 12,
      );
      s.beginColorPush(const Offset(6.5, 6));
      s.updateColorPush(const Offset(7, 6), diameter: 8, strength: 1);
      expect(s.read(7, 6), 0x80ff0000);
      s.cancel();
      s.setAlphaLocked(0, true);
      s.beginColorPush(const Offset(6.5, 6));
      s.updateColorPush(const Offset(7, 6), diameter: 8, strength: 1);
      expect(s.read(7, 6), 0);
      expect(s.read(6, 6), 0xffff0000);
      expect(s.finish(), false);
    },
  );

  test('displacement is capped at half radius even for a fast jump', () async {
    final s = await painted(
      const Rect.fromLTWH(195, 20, 1, 1),
      width: 225,
      height: 40,
    );
    s.beginColorPush(const Offset(0, 20));
    s.updateColorPush(const Offset(200, 20), diameter: 20, strength: 1);
    expect(s.read(200, 20), 0xff0000ff);
    expect(s.finish(), true);
    s.undo();
    s.beginColorPush(const Offset(0, 20));
    s.updateColorPush(const Offset(200, 20), diameter: 20, strength: 0);
    expect(s.finish(), false);
  });

  test('a tap and an empty or locked layer cannot add a paint step', () {
    final s = Sketch(width: 128, height: 128);
    s.beginColorPush(const Offset(0, 0));
    expect(
      s.updateColorPush(const Offset(0, 0), diameter: 192, strength: 1),
      false,
    );
    expect(s.finish(), false);
    s.beginColorPush(const Offset(0, 0));
    expect(
      s.updateColorPush(const Offset(-3.2, 1.3), diameter: 9999, strength: 1),
      false,
    );
    expect(s.finish(), false);
    s.setLayerLocked(0, true);
    expect(s.beginColorPush(const Offset(30, 30)), false);
    expect(
      s.updateColorPush(const Offset(40, 40), diameter: 10, strength: 1),
      false,
    );
  });
}
