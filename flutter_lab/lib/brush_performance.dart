import 'dart:math' as math;
import 'dart:ui';

import 'brush_catalog.dart';
import 'sketch.dart';

enum BrushRating {
  smooth('Smooth'),
  moderate('May lag'),
  heavy('Likely to lag');

  const BrushRating(this.label);
  final String label;

  // Reserve half a 60 Hz frame for input, compositing and presentation.
  static BrushRating at(double ms) => ms < 1000 / 120
      ? smooth
      : ms < 1000 / 60
      ? moderate
      : heavy;
}

class BrushProbe {
  BrushProbe.library(LibraryBrush brush, {this.pixel, String? title})
    : brush = brush,
      name = title ?? brush.name,
      id = brush.id,
      size = brush.size,
      nib = null;

  BrushProbe.builtIn(this.name, this.nib)
    : brush = null,
      pixel = null,
      id = nib?.name ?? 'sketch-pencil',
      size = nib == null ? 9 : 18;

  final String name, id;
  final double size;
  final LibraryBrush? brush;
  final PixelTip? pixel;
  final InkNib? nib;
}

// Runs in a worker isolate. Time only the CPU paint path, excluding setup,
// isolate startup, image presentation and project I/O.
double measureBrush(BrushProbe probe) {
  final doc = Sketch(width: 1024, height: 768)
    ..retainLastStroke = true
    ..tool = probe.brush == null && probe.nib == null
        ? DrawingTool.pencil
        : DrawingTool.pen
    ..nib = probe.nib ?? InkNib.pressure
    ..pixelTip = probe.pixel
    ..libraryBrush = probe.brush
    ..size = probe.size;
  final times = <int>[];
  final clock = Stopwatch();
  final budget = Stopwatch()..start();
  // Two 120 Hz input samples per 60 Hz frame. Warm the tip and texture
  // caches before measuring three passes over the same pressure ramp.
  for (var pass = 0; pass <= 3; pass++) {
    // Include pen-down in each 16-frame pass so sparse, expensive stamps
    // are represented in the 95th percentile even at very large sizes.
    for (var i = 0; i < 32; i++) {
      final t = i / 31, strength = math.cos(math.pi * t).abs();
      final point = Offset(320 + 384 * t, 384 + 64 * math.sin(2 * math.pi * t));
      clock.start();
      if (i == 0) {
        doc.start(point, 1, 0, .4);
      } else {
        doc.extend(point, .2 + .8 * strength, 1.1 * strength, .4);
      }
      // Closing and shading a traced bubble is part of its last frame.
      if (i == 31 && probe.brush?.style == TipStyle.bubble) doc.finish();
      clock.stop();
      // Bound work between samples for very dense or oversized imports.
      if (budget.elapsedMilliseconds > 3000) return double.infinity;
      if (i.isOdd) {
        if (pass > 0) times.add(clock.elapsedMicroseconds);
        clock.reset();
      }
    }
    if (probe.brush?.style != TipStyle.bubble) doc.finish();
  }
  times.sort();
  return times[(times.length * .95).ceil() - 1] / 1000;
}
