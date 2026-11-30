import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  late List<LibraryBrush> brushes;
  setUp(() {
    brushes = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    );
  });
  LibraryBrush brush(String id) => brushes.singleWhere((b) => b.id == id);
  test(
    'the native preset packages cover all engines and all bundled manga masks',
    () {
      expect(brushes.length, 15);
      final stamp = brush('calligraphy-v1');
      expect(stamp.aspect, closeTo(.16, .0001));
      expect(stamp.angle, closeTo(-35 * math.pi / 180, .0001));
      expect(brush('jetpack-stamp-v1').size, 180);
      final hatch = brush('manga-hatch-v1');
      expect(hatch.textureAt(8, 0), 1);
      expect(hatch.textureAt(10, 0), 0);
      expect(hatch.textureAt(136, 128), hatch.textureAt(8, 0));
    },
  );
  test(
    'Manga opacity comes from the native mask and remains aligned across a tile boundary',
    () {
      final hatch = brush('manga-lines-v1');
      final s = Sketch()
        ..tool = DrawingTool.pen
        ..libraryBrush = hatch
        ..size = 48;
      s.start(const Offset(108, 130), 1, 0, 0);
      s.extend(const Offset(150, 130), 1, 0, 0);
      s.finish();
      for (final x in [118, 128, 135]) {
        expect(s.read(x, 128), s.color);
        expect(s.read(x, 131), 0);
      }
    },
  );
  test(
    'brush pressure, width, settings and reset reach the shared painter',
    () {
      final ink = brush('ink-v1');
      int geometry(double p) {
        final s = Sketch()
          ..tool = DrawingTool.pen
          ..libraryBrush = ink
          ..size = 40;
        s.start(const Offset(64, 64), p, 0, 0);
        s.finish();
        return s.tiles.expand((t) => t).where((v) => v != 0).length;
      }

      expect(geometry(.1), lessThan(geometry(1)));
      ink.minWidth = 1;
      expect(geometry(.1), geometry(1));
      ink.opacity = .5;
      final other = brushes.firstWhere((b) => b.id == 'ink-v1')
        ..restore(ink.preferences());
      expect(other.minWidth, 1);
      expect(other.opacity, .5);
      other.reset();
      expect(other.minWidth, closeTo(.09, .0001));
      expect(other.opacity, 1);
    },
  );
}
