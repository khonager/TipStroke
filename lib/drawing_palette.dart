import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'sketch.dart';

const maxAverageColors = 10;

/// The native shelf samples painted coverage on a 72 by 72 grid, ignoring paper.
List<int> drawingPalette(
  Sketch doc,
  int limit, {
  bool originalImageColors = false,
  ValueChanged<int>? onMean,
}) {
  final histogram = <int, int>{};
  for (final _ in _sampleRows(doc, originalImageColors, histogram, onMean)) {}
  return _palette((histogram, limit));
}

/// Collects the small coverage histogram between input events. Only that
/// histogram crosses isolates when a detailed image needs color clustering.
Future<List<int>?> backgroundDrawingPalette(
  Sketch doc,
  int limit, {
  required bool originalImageColors,
  required bool Function() cancelled,
  ValueChanged<int>? onMean,
}) async {
  final histogram = <int, int>{};
  if (cancelled()) return null;
  final slice = Stopwatch()..start();
  for (final _ in _sampleRows(doc, originalImageColors, histogram, onMean)) {
    if (slice.elapsedMicroseconds < 2000) continue;
    await Future<void>.delayed(Duration.zero);
    if (cancelled()) return null;
    slice.reset();
  }
  if (cancelled()) return null;
  final input = (histogram, limit);
  return histogram.length <= 32 ? _palette(input) : compute(_palette, input);
}

Iterable<int> _sampleRows(
  Sketch doc,
  bool originalImageColors,
  Map<int, int> histogram,
  ValueChanged<int>? onMean,
) sync* {
  final full = onMean != null && (originalImageColors || doc.previewBase != null || doc.needsBackgroundInTiles);
  int r = 0, g = 0, b = 0, n = 0;
  final columns = math.min(doc.width, 72), rows = math.min(doc.height, 72);
  for (int row = 0; row < rows; row++) {
    final y = (row * 2 + 1) * doc.height ~/ (2 * rows);
    for (int column = 0; column < columns; column++) {
      final x = (column * 2 + 1) * doc.width ~/ (2 * columns);
      final pixel = doc.compositePixel(
        x,
        y,
        includeBackground: false,
        originalImageColors: originalImageColors,
      );
      final alpha = pixel >>> 24;
      if (onMean != null) {
        // Reuse the sampled foreground for normal source-over layers.
        // Image-source palettes and non-normal blends require the actual
        // display composite. Transparent paper uses the tab's neutral matte.
        final shown = full
            ? doc.compositePixel(x, y)
            : Sketch.blend(doc.backgroundAt(x, y), pixel, 1);
        final opaque = Sketch.blend(0xff808080, shown, 1);
        r += (opaque >> 16) & 255;
        g += (opaque >> 8) & 255;
        b += opaque & 255;
        n++;
      }
      if (alpha < 20) continue;
      final key =
          ((pixel >>> 12) & 0xf00) |
          ((pixel >>> 8) & 0xf0) |
          ((pixel >>> 4) & 0xf);
      histogram[key] = (histogram[key] ?? 0) + alpha;
    }
    yield row;
  }
  if (n > 0) {
    onMean!(0xff000000 | ((r / n).round() << 16) |
        ((g / n).round() << 8) | (b / n).round());
  }
}

List<int> _palette((Map<int, int>, int) input) {
  final (histogram, limit) = input;
  if (histogram.isEmpty) return [];
  final points = histogram.entries
      .map(
        (entry) => (
          r: ((entry.key >>> 8) & 15) * 17.0,
          g: ((entry.key >>> 4) & 15) * 17.0,
          b: (entry.key & 15) * 17.0,
          weight: entry.value,
        ),
      )
      .toList();
  final count = math.min(limit.clamp(1, maxAverageColors), points.length);
  final first = points.reduce((a, b) => a.weight >= b.weight ? a : b);
  final centers = [(r: first.r, g: first.g, b: first.b)];
  double distance(int i, int center) {
    final p = points[i], c = centers[center];
    final dr = p.r - c.r, dg = p.g - c.g, db = p.b - c.b;
    return dr * dr * .30 + dg * dg * .59 + db * db * .11;
  }

  int nearest(int i) {
    var best = 0;
    for (int j = 1; j < centers.length; j++) {
      if (distance(i, j) < distance(i, best)) best = j;
    }
    return best;
  }

  while (centers.length < count) {
    double largest = -1;
    var index = 0;
    for (int i = 0; i < points.length; i++) {
      final d = distance(i, nearest(i)) * math.sqrt(points[i].weight);
      if (d > largest) {
        largest = d;
        index = i;
      }
    }
    final p = points[index];
    centers.add((r: p.r, g: p.g, b: p.b));
  }
  final weights = List.filled(count, 0);
  for (int iteration = 0; iteration < 8; iteration++) {
    final red = List.filled(count, 0.0),
        green = List.filled(count, 0.0),
        blue = List.filled(count, 0.0);
    weights.fillRange(0, count, 0);
    for (int i = 0; i < points.length; i++) {
      final j = nearest(i), p = points[i];
      weights[j] += p.weight;
      red[j] += p.r * p.weight;
      green[j] += p.g * p.weight;
      blue[j] += p.b * p.weight;
    }
    if (iteration < 7) {
      for (int j = 0; j < count; j++) {
        final w = weights[j];
        if (w > 0)
          centers[j] = (r: red[j] / w, g: green[j] / w, b: blue[j] / w);
      }
    }
  }
  final order = List.generate(count, (j) => j)
    ..sort((a, b) {
      final byWeight = weights[b].compareTo(weights[a]);
      return byWeight == 0 ? a.compareTo(b) : byWeight;
    });
  return [
    for (final j in order)
      if (weights[j] > 0)
        0xff000000 |
            (centers[j].r.round() << 16) |
            (centers[j].g.round() << 8) |
            centers[j].b.round(),
  ];
}
