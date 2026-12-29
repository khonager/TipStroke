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
      nib = null;

  BrushProbe.builtIn(this.name, this.nib)
    : brush = null,
      pixel = null,
      id = nib?.name ?? 'sketch-pencil';

  final String name, id;
  bool get isPixel => pixel != null || brush?.pixelMode != null;
  List<int> get sizes =>
      isPixel ? const [1, 8, 32] : const [16, 96, 512, 1024, 4096, 65536];
  bool get testSide => brush?.pencil == true || nib == InkNib.tiltShading ||
      (brush == null && nib == null);
  final LibraryBrush? brush;
  final PixelTip? pixel;
  final InkNib? nib;
}

typedef BrushTrial = ({BrushProbe probe, int diameter});

class BrushTiming {
  const BrushTiming(
    this.curve,
    this.sweep,
    this.peak, {
    this.curveFrames = 48,
    this.sweepFrames = 48,
    this.side,
    this.sideFrames = 48,
  });
  // Infinity means the work budget was exceeded. NaN means none of
  // the measured passes changed any pixels, so no p95 is meaningful.
  final double curve, sweep, peak;
  final double? side;
  final int curveFrames, sweepFrames, sideFrames;
  Map<String, double> get paths => {
    'curve': curve,
    'sweep': sweep,
    if (side != null) 'side': side!,
  };
  int get timeouts => paths.values.where((v) => v.isInfinite).length;
  bool get empty => paths.values.any((v) => v.isNaN);
  double get worst => paths.values.where((v) => !v.isNaN).fold(-1.0, math.max);
  String get limitingPath {
    final ms = worst;
    return paths.keys.firstWhere((key) => paths[key] == ms, orElse: () => 'curve');
  }
}

// Run one size per worker so a Stop request takes effect between sizes. Bound
// each path independently so a pathological sweep cannot skip the maximum.
BrushTiming measureBrush(BrushTrial trial) {
  final probe = trial.probe;
  var peak = 0, curveFrames = 0, sweepFrames = 0, sideFrames = 0;
  double measurePath(bool sweep, {bool side = false}) {
    final doc = Sketch(width: 1024, height: 768)
      ..retainLastStroke = true
      ..tool = probe.brush == null && probe.nib == null
          ? DrawingTool.pencil
          : DrawingTool.pen
      ..nib = probe.nib ?? InkNib.pressure
      ..pixelTip = probe.pixel
      ..libraryBrush = probe.brush
      ..size = trial.diameter.toDouble();
    var painted = false;
    final times = <int>[];
    final clock = Stopwatch();
    final budget = Stopwatch()..start();
    // Warm up, then collect 48 frames, including four pen-down and
    // pen-up frames. Repeated passes exercise overdraw on occupied tiles.
    for (var pass = 0; pass < 5; pass++) {
      // Reusing the same opaque color can hit the already-painted fast path
      // for an entire pass, particularly when one dab fills the canvas.
      doc.color = pass.isEven ? 0xff225a91 : 0xffb93647;
      Offset? last;
      final count = pass == 0 ? 6 : 24;
      for (var i = 0; i < count; i++) {
        final t = i / 23;
        final phase = 2 * math.pi * t;
        final strength = math.cos(phase / 2).abs();
        final point = sweep
            ? Offset(
                512 - 400 * math.cos(phase),
                384 + 190 * math.sin(phase * 2),
              )
            : Offset(320 + 384 * t, 384 + 64 * math.sin(phase));
        final pressure = side ? .2 + .45 * strength : sweep ? 1.0 : .15 + .85 * strength;
        final tilt = side ? 1.2 : sweep ? 0.0 : 1.2 * strength;
        doc.strokeSpeed = last == null ? 0 : (point - last).distance * 120;
        last = point;
        clock.start();
        if (i == 0) {
          doc.start(point, pressure, tilt, phase);
        } else {
          doc.extend(point, pressure, tilt, phase);
        }
        if (i == count - 1 && doc.finish() && pass > 0) painted = true;
        clock.stop();
        if (i.isOdd) {
          if (pass > 0) {
            times.add(clock.elapsedMicroseconds);
            peak = math.max(peak, clock.elapsedMicroseconds);
          }
          clock.reset();
        }
        if (budget.elapsedMilliseconds > 750) {
          if (side) {
            sideFrames = times.length;
          } else if (sweep) {
            sweepFrames = times.length;
          } else {
            curveFrames = times.length;
          }
          return double.infinity;
        }
      }
    }
    if (side) {
      sideFrames = times.length;
    } else if (sweep) {
      sweepFrames = times.length;
    } else {
      curveFrames = times.length;
    }
    if (!painted) return double.nan;
    times.sort();
    return times[(times.length * .95).ceil() - 1] / 1000;
  }

  final curve = measurePath(false);
  final sweep = measurePath(true);
  final side = probe.testSide ? measurePath(true, side: true) : null;
  return BrushTiming(
    curve,
    sweep,
    peak / 1000,
    curveFrames: curveFrames,
    sweepFrames: sweepFrames,
    side: side,
    sideFrames: sideFrames,
  );
}
