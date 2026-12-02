import 'dart:ui';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

const ink = 0xff161622, paint = 0xffee9966;

Future<void> strip(Sketch doc, Rect rect, int color) async {
  doc.selection = rect;
  doc.color = color;
  await doc.fillAt(rect.left.floor(), rect.top.floor());
  doc.selection = null;
}

void main() {
  for (final alphaLocked in [false, true]) {
    test(
      'refill replaces the old background in a soft edge, alpha lock $alphaLocked',
      () async {
        final s = Sketch(width: 20, height: 12);
        final tile = Uint32List(Sketch.tilePixels);
        for (var y = 0; y < 12; y++) {
          for (var x = 0; x < 20; x++) {
            tile[y * Sketch.tileSize + x] = switch (x) {
              6 => 0xffc0c0c0,
              7 || 9 => 0xff808080,
              8 => 0xff000000,
              _ => 0xffffffff,
            };
          }
        }
        s.addImportedTiles(0, {0: tile});
        s.setAlphaLocked(0, alphaLocked);
        final history = s.undoCount;
        s.color = 0xffff0000;
        expect(await s.fillAt(2, 6), isTrue);
        expect(s.read(2, 6), 0xffff0000);
        expect(s.read(6, 6), 0xffc00000);
        expect(s.read(7, 6), 0xff800000);
        expect(s.read(8, 6), 0xff000000);
        expect(s.read(9, 6), 0xff808080);
        expect(s.undoCount, history + 1);
        s.undo();
        expect(s.read(7, 6), 0xff808080);
        s.redo();
        expect(s.read(6, 6), 0xffc00000);
        expect(s.read(7, 6), 0xff800000);
      },
    );
  }

  test('a narrow intentional channel can still be filled directly', () async {
    final s = Sketch(width: 20, height: 20);
    await strip(s, const Rect.fromLTWH(7, 0, 1, 20), ink);
    await strip(s, const Rect.fromLTWH(9, 0, 1, 20), ink);
    s.color = paint;
    expect(await s.fillAt(8, 10, gap: 2), isTrue);
    expect(s.read(8, 0), paint);
    expect(s.read(8, 19), paint);
    expect(s.read(10, 10), 0);
    expect(s.read(6, 10), 0);
  });

  test('a broken one-pixel diagonal still separates both sides', () async {
    final s = Sketch(width: 20, height: 20);
    for (int n = 0; n < 20; n++) {
      if (n != 10)
        await strip(s, Rect.fromLTWH(n.toDouble(), n.toDouble(), 1, 1), ink);
    }
    s.color = paint;
    expect(await s.fillAt(12, 4, gap: 1), isTrue);
    expect(s.read(0, 19), 0);
    expect(s.read(19, 0), paint);
  });

  test(
    'drop contains a two-pixel break across sparse tiles and undoes in one step',
    () async {
      final s = Sketch(width: 256, height: 24);
      await strip(s, const Rect.fromLTWH(0, 10, 127, 1), ink);
      await strip(s, const Rect.fromLTWH(129, 10, 127, 1), ink);
      final history = s.undoCount;
      s.color = paint;
      final plan = s.prepareFill(125, 5, paint, gap: 2)!;
      await plan.warm();
      expect(s.read(132, 9), 0);
      expect(await s.fillAt(125, 6, gap: 2, prepared: plan), isTrue);
      expect(s.read(132, 9), paint);
      expect(s.read(128, 11), 0);
      expect(s.read(126, 10), ink);
      expect(s.undoCount, history + 1);
      s.undo();
      expect(s.read(132, 9), 0);
      s.redo();
      expect(s.read(132, 9), paint);
      s.undo();
      final stale = s.prepareFill(125, 5, paint, gap: 2)!;
      expect(await s.fillAt(125, 5, gap: 1, prepared: stale), isTrue);
      expect(stale.cancelled, isTrue);
      expect(s.read(128, 11), paint);
    },
  );

  test(
    'fill backs only the inner anti-aliased edge and preserves the outline',
    () async {
      final s = Sketch(width: 20, height: 12);
      const fringe = 0x70161622;
      await strip(s, const Rect.fromLTWH(8, 0, 1, 12), ink);
      await strip(s, const Rect.fromLTWH(7, 0, 1, 12), fringe);
      await strip(s, const Rect.fromLTWH(9, 0, 1, 12), fringe);
      s.color = paint;
      expect(await s.fillAt(3, 5, gap: 1), isTrue);
      expect(s.read(6, 5), paint);
      expect(s.read(7, 5), Sketch.blend(paint, fringe, 1));
      expect(s.read(8, 5), ink);
      expect(s.read(9, 5), fringe);
      expect(s.read(10, 5), 0);
      s.undo();
      expect(s.read(7, 5), fringe);
      expect(s.read(6, 5), 0);
    },
  );

  test(
    'gap closure on an alpha-locked cel reads its original boundary',
    () async {
      final s = Sketch(width: 24, height: 20)..color = 0xffffffff;
      await s.fillAt(0, 0);
      await strip(s, const Rect.fromLTWH(12, 0, 1, 10), ink);
      await strip(s, const Rect.fromLTWH(12, 11, 1, 9), ink);
      s.setAlphaLocked(0, true);
      s.color = paint;
      expect(await s.fillAt(5, 5, gap: 1), isTrue);
      expect(s.read(11, 13), paint);
      expect(s.read(13, 13), 0xffffffff);
      s.undo();
      expect(await s.fillAt(5, 5, gap: 0), isTrue);
      expect(s.read(13, 13), paint);
    },
  );
}
