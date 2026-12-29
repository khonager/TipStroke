import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test(
    'live lasso closes at the tip, retraces, and preserves committed snapshots until release',
    () {
      final s = Sketch(width: 260, height: 70)
        ..tool = DrawingTool.pen
        ..color = 0xff12cd34
        ..tipOpacity = .5;
      final l = s.beginLassoFill(const Offset(120, 10))!;
      l.extend(const Offset(140, 10));
      expect(s.allocatedTileCount, 0);
      l.extend(const Offset(140, 40));
      expect(s.read(138, 15), 0x8012cd34);
      expect(s.read(121, 33), 0);
      l.extend(const Offset(120, 40));
      expect(s.read(121, 33), 0x8012cd34);
      expect(s.snapshotForDisk().layers.single.tiles, isEmpty);
      l.extend(const Offset(140, 40));
      expect(s.read(121, 33), 0);
      expect(s.read(138, 15), 0x8012cd34);
      expect(l.finish(), true);
      expect((s.undoCount, s.allocatedTileCount), (1, 2));
      s.undo();
      expect(s.allocatedTileCount, 0);
      s.redo();
      expect(s.read(138, 15), 0x8012cd34);
    },
  );
  test(
    'a cancelled or fully retraced lasso leaves no tiles and no history',
    () {
      final s = Sketch(width: 64, height: 64);
      for (final cancel in [false, true]) {
        final l = s.beginLassoFill(const Offset(4, 4))!
          ..extend(const Offset(48, 4))
          ..extend(const Offset(48, 48));
        if (cancel) {
          s.cancel();
        } else {
          l.extend(const Offset(48, 4));
        }
        expect(l.finish(), false);
        expect(s.allocatedTileCount, 0);
        expect(s.undoCount, 0);
      }
    },
  );
  test(
    'self intersections use even-odd coverage, selections and soft reference clips',
    () {
      final s = Sketch(width: 64, height: 64)..color = 0xffff0000;
      s.addImportedTiles(0, {
        0: Uint32List(Sketch.tilePixels)
          ..fillRange(0, Sketch.tilePixels, 0x80000000),
      });
      s.setReferenceLayer(0, true);
      s.addLayer();
      s.selection = const Rect.fromLTRB(12, 5, 50, 53);
      final l = s.beginLassoFill(const Offset(6, 6))!
        ..extend(const Offset(48, 48))
        ..extend(const Offset(6, 48))
        ..extend(const Offset(48, 6));
      expect(l.finish(), true);
      expect(s.read(27, 13), 0x80ff0000);
      expect(s.read(27, 41), 0x80ff0000);
      expect(s.read(14, 26), 0);
      expect(s.read(9, 8), 0);
    },
  );
  test('mirrored lasso overlap retains a single application of opacity', () {
    final s = Sketch(width: 64, height: 64)
      ..color = 0xff987654
      ..tipOpacity = .5;
    s.aids.mirrorCopies = 2;
    final l = s.beginLassoFill(const Offset(12, 12))!
      ..extend(const Offset(36, 12))
      ..extend(const Offset(36, 48))
      ..extend(const Offset(12, 48));
    expect(l.finish(), true);
    for (final x in [15, 30, 33, 49]) {
      expect(s.read(x, 25), 0x80987654);
    }
    expect(s.undoCount, 1);
  });
}
