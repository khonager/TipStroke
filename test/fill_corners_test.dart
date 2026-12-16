import 'dart:io';
import 'dart:ui';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test(
    'diagonal cleanup leaves the far side of a one-pixel line alone',
    () async {
      final doc = Sketch(width: 20, height: 20)..color = 0xffaa3322;
      final tile = Uint32List(Sketch.tilePixels);
      for (var y = 0; y < 20; y++) {
        tile[y * Sketch.tileSize + y] = 0xff232323;
        if (y > 0) tile[y * Sketch.tileSize + y - 1] = 0x80232323;
      }
      doc.addImportedTiles(0, {0: tile});
      await doc.fillAt(15, 2);
      expect(doc.read(11, 10), doc.color);
      expect(doc.read(10, 10), 0xff232323);
      expect(doc.read(9, 10), 0x80232323);
      expect(doc.read(8, 10), 0);
    },
  );

  test(
    'stock Ink tapers fill to the tip with gap closing off and on',
    () async {
      final ink = LibraryBrush.parse(
        File('assets/brushes/android_presets.json').readAsStringSync(),
      ).singleWhere((brush) => brush.name == 'Ink');
      for (final gap in [0, 1])
        for (final h in [20, 30, 40, 50])
          for (final offset in [0.0, 0.5]) {
            final doc = Sketch(width: 256, height: 128)
              ..tool = DrawingTool.pen
              ..libraryBrush = ink
              ..color = 0xff232323
              ..size = 12;
            final y = 64 + offset;
            doc.start(Offset(222, y - h), 1, 0, 0);
            for (final p in [
              Offset(18, y),
              Offset(222, y + h),
              Offset(222, y - h),
            ])
              doc.extend(p, 1, 0, 0);
            doc.finish();
            expect(
              await doc.beginEditableFill(180, 64, gap: gap)!.finish(),
              isTrue,
            );
            for (int x = 20; x < 210; x++) {
              if (doc.read(x, 64) != doc.color)
                fail('missed $x with gap $gap, height $h, y $y');
            }
            expect(doc.read(180, 5), 0);
            expect(doc.read(230, 64), 0);
          }
    },
  );

  test(
    'pinhole behind a soft edge respects selection, undo and solid dividers',
    () async {
      const line = 0xff232323, fringe = 0x80232323, paint = 0xffff2080;
      final doc = Sketch(width: 20, height: 20)..color = paint;
      final tile = Uint32List(Sketch.tilePixels);
      for (var y = 0; y < 20; y++) {
        for (var x = 6; x < 12; x++) {
          tile[y * Sketch.tileSize + x] = x == 6 ? fringe : line;
        }
      }
      // The first hole touches a translucent edge, the second is behind solid ink.
      tile[10 * Sketch.tileSize + 7] = 0;
      tile[10 * Sketch.tileSize + 9] = 0;
      doc.addImportedTiles(0, {0: tile});
      doc.selection = const Rect.fromLTWH(0, 0, 7, 20);
      expect(await doc.fillAt(1, 10), isTrue);
      expect(doc.read(7, 10), 0);
      doc.undo();
      doc.selection = null;
      final history = doc.undoCount;
      expect(await doc.fillAt(1, 10), isTrue);
      expect(doc.read(6, 10), Sketch.blend(paint, fringe, 1));
      expect(doc.read(7, 10), paint);
      expect(doc.read(8, 10), line);
      expect(doc.read(9, 10), 0);
      expect(doc.read(12, 10), 0);
      expect(doc.undoCount, history + 1);
      doc.undo();
      expect(doc.read(7, 10), 0);
      doc.redo();
      expect(doc.read(7, 10), paint);
    },
  );

  test(
    'a narrow break leading outside stays closed across a tile seam',
    () async {
      final doc = Sketch(width: 256, height: 30)..color = 0xff112233;
      final left = Uint32List(Sketch.tilePixels);
      final right = Uint32List(Sketch.tilePixels);
      for (final tile in [left, right]) {
        tile.fillRange(10 * Sketch.tileSize, 11 * Sketch.tileSize, 0xff5588aa);
      }
      right[10 * Sketch.tileSize] = 0;
      doc.addImportedTiles(0, {0: left, 1: right});
      await doc.fillAt(127, 8, gap: 1);
      expect(doc.read(128, 9), doc.color);
      expect(doc.read(128, 11), 0);
      expect(doc.read(128, 10), 0);
    },
  );
}
