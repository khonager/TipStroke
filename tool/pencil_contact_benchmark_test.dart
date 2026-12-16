import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/brush_catalog.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test('large Pencil upright and side contact across twenty updates', () {
    final tip = LibraryBrush.parse(
      File('assets/brushes/android_presets.json').readAsStringSync(),
    ).singleWhere((brush) => brush.id == 'pencil-v1');
    for (final tilt in [0.0, 1.2]) {
      final times = <int>[];
      var painted = 0;
      for (int attempt = 0; attempt < 6; attempt++) {
        final doc = Sketch(width: 1024, height: 1024)
          ..tool = DrawingTool.pen
          ..libraryBrush = tip
          ..size = 256;
        final timer = Stopwatch()..start();
        doc.start(const Offset(452, 512), .85, tilt, .37);
        for (int i = 1; i <= 20; i++) {
          doc.extend(Offset(452 + i * 6, 512), .85, tilt, .37);
        }
        doc.finish();
        timer.stop();
        if (attempt > 0) times.add(timer.elapsedMicroseconds);
        if (attempt == 0) {
          painted = doc.tiles.fold<int>(
            0,
            (sum, tile) => sum + tile.where((p) => p >>> 24 > 0).length,
          );
        }
      }
      times.sort();
      expect(painted, greaterThan(0));
      print(
        '256px Pencil at ${tilt.toStringAsFixed(1)} radians, 20 updates: ${times[2]} µs, $painted painted pixels',
      );
    }
  });
}
