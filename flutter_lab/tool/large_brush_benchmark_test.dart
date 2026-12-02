// flutter test tool/large_brush_benchmark_test.dart -r expanded
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ink_lab/sketch.dart';

void main() {
  test('large brush processing on the same 20 pointer updates', () {
    int draw(int side, int width, DrawingTool tool) {
      final doc = Sketch(width: side, height: side)
        ..tool = DrawingTool.pen
        ..nib = InkNib.direct;
      final center = Offset(side / 2, side / 2);
      if (tool == DrawingTool.eraser || tool == DrawingTool.smudge) {
        doc.size = width.toDouble();
        doc.start(center, 1, 0, 0);
        doc.finish();
      }
      doc.tool = tool;
      doc.size = width.toDouble();
      final start = center - const Offset(60, 0);
      final clock = Stopwatch()..start();
      doc.start(start, 1, 0, 0);
      for (int i = 1; i <= 20; i++) {
        doc.extend(start + Offset(6.0 * i, 0), 1, 0, 0);
      }
      doc.finish();
      return clock.elapsedMicroseconds;
    }

    for (final side in [1024, 4096]) {
      for (final width in [64, 256, 512]) {
        for (final tool in [
          DrawingTool.pen,
          DrawingTool.pencil,
          DrawingTool.eraser,
          DrawingTool.smudge,
        ]) {
          draw(side, width, tool);
          final times = List.generate(5, (_) => draw(side, width, tool))
            ..sort();
          print('${side}x$side, ${width}px, ${tool.name}: ${times[2]} µs');
        }
      }
    }
  });
}
