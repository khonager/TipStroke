import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test('Tilt shader broadens a stroke at typical pen angles in both orientations', () {
    for (final bearing in [0.0, math.pi / 2]) {
      int widthAt(double degrees) {
        final doc = Sketch(width: 180, height: 100)
          ..tool = DrawingTool.pen
          ..nib = InkNib.tiltShading
          ..size = 24;
        final tilt = degrees * math.pi / 180;
        doc.start(const Offset(25, 50), .75, tilt, bearing);
        doc.extend(const Offset(155, 50), .75, tilt, bearing);
        doc.finish();
        final rows = [
          for (int y = 0; y < doc.height; y++)
            if (doc.read(90, y) >>> 24 != 0) y,
        ];
        return rows.last - rows.first + 1;
      }

      final upright = widthAt(0), middle = widthAt(45), low = widthAt(73);
      expect(middle, greaterThan(upright * 1.6));
      expect(low, greaterThan(middle));
      expect(widthAt(80), greaterThan(low));
    }
  });

  test('tilted pencil coverage across scanlines and document boundaries', () {
    final pencil = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    ).singleWhere((brush) => brush.name == 'Pencil');
    // Full bounding-box scans with the native paper grain, without ellipse clipping.
    final expected = {
      0.0: 2363369950,
      .4: 2074342420,
      1.57: 3344064934,
      2.19: 1879727982,
      -1.16: 1668687276,
    };
    for (final angle in expected.keys) {
      final doc = Sketch(width: 333, height: 227)
        ..tool = DrawingTool.pen
        ..libraryBrush = pencil
        ..color = 0xc337492b
        ..size = 320;
      doc.start(const Offset(4.3, 17.8), .81, .96, angle);
      for (var i = 1; i <= 8; i++) {
        doc.extend(
          Offset(4.3 + 39 * i, 17.8 + 24 * i),
          .35 + i * .07,
          .83,
          angle,
        );
      }
      doc.finish();
      var hash = 0;
      for (var y = 0; y < doc.height; y++) {
        for (var x = 0; x < doc.width; x++) {
          hash = ((hash * 16777619) ^ doc.read(x, y)) & 0xffffffff;
        }
      }
      expect(hash, expected[angle], reason: 'Pencil direction $angle');
    }
  });
}
