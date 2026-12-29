part of 'sketch.dart';

/// Wide closing can span a whole wedge between overlapping ends. Trace
/// each stroke inward from the rim of a small window to find its loose end.
/// Accept a narrower cut only if a local flood proves it still separates
/// the reached side from the rest of the canvas.
extension _FillBridge on PreparedFill {
  // Thin and axis-aligned openings already have a cut in the mask.
  // Infer its direction from the extent and the ink at either end.
  Offset _cutDirection(List<int> cut, Rect bounds) {
    if (cut.length == 1) {
      final x = cut.first % width, y = cut.first ~/ width;
      bool wall(int x, int y) =>
          x >= 0 &&
          y >= 0 &&
          x < width &&
          y < height &&
          !boundary._matches(
            layer.paintPixel(source[_key(x, y)]?[_bit(x, y)] ?? 0),
          );
      for (final (dx, dy) in const [(0, 1), (1, 0), (1, 1), (1, -1)]) {
        if (wall(x - dx, y - dy) && wall(x + dx, y + dy))
          return Offset(dx.toDouble(), dy.toDouble());
      }
    }
    if (bounds.width >= bounds.height * 2) return Offset(bounds.width, 0);
    if (bounds.height >= bounds.width * 2) return Offset(0, bounds.height);
    var covariance = 0.0;
    for (final p in cut) {
      covariance +=
          (p % width + .5 - bounds.center.dx) *
          (p ~/ width + .5 - bounds.center.dy);
    }
    return Offset(
      bounds.width,
      covariance < 0 ? -bounds.height : bounds.height,
    );
  }

  List<int>? _bridge(
    List<int> component,
    List<int> entrances,
    int left,
    int top,
    int right,
    int bottom,
  ) {
    if (gap < 3 ||
        right - left < 2 ||
        bottom - top < 2 ||
        right - left > 4 * gap ||
        bottom - top > 4 * gap ||
        entrances.isEmpty)
      return null;
    final pad = gap ~/ 2 + 2;
    left = math.max(0, left - pad);
    top = math.max(0, top - pad);
    right = math.min(width - 1, right + pad);
    bottom = math.min(height - 1, bottom + pad);
    // Sentinel border keeps neighbor offsets safe at document edges.
    final stride = right - left + 3, rows = bottom - top + 3;
    int local(int p) => (p ~/ width - top + 1) * stride + p % width - left + 1;
    int global(int i) =>
        (i ~/ stride + top - 1) * width + i % stride + left - 1;
    bool rim(int i) =>
        i % stride == 1 ||
        i % stride == stride - 2 ||
        i ~/ stride == 1 ||
        i ~/ stride == rows - 2;
    const wall = 1, open = 2, traced = 3, measured = 4;
    final cells = Uint8List(stride * rows);
    for (var y = top; y <= bottom; y++) {
      for (var x = left; x <= right; x++) {
        final value = source[_key(x, y)]?[_bit(x, y)] ?? 0;
        cells[local(y * width + x)] =
            boundary._matches(layer.paintPixel(value)) &&
                !boundary._isGrain(x, y)
            ? open
            : wall;
      }
    }
    final around = [
      -1,
      1,
      -stride,
      stride,
      -stride - 1,
      -stride + 1,
      stride - 1,
      stride + 1,
    ];
    final ends = <int>[];
    for (final p in component) {
      for (final d in around) {
        final start = local(p) + d;
        if (cells[start] != wall) continue;
        if (ends.length == 2) return null;
        final stroke = [start], wave = <int>[];
        cells[start] = traced;
        for (var i = 0; i < stroke.length; i++) {
          final a = stroke[i];
          if (rim(a)) wave.add(a);
          for (final step in around) {
            final n = a + step;
            if (cells[n] == wall) {
              cells[n] = traced;
              stroke.add(n);
            }
          }
        }
        if (wave.isEmpty) return null;
        for (final a in wave) {
          cells[a] = measured;
        }
        for (var i = 0; i < wave.length; i++) {
          for (final step in around) {
            final n = wave[i] + step;
            if (cells[n] == traced) {
              cells[n] = measured;
              wave.add(n);
            }
          }
        }
        ends.add(wave.last);
      }
    }
    if (ends.length != 2) return null;
    final a = ends.first, b = ends.last;
    final dx = b % stride - a % stride, dy = b ~/ stride - a ~/ stride;
    final steps = math.max(dx.abs(), dy.abs());
    if (steps > gap + 1 || steps < 2) return null;
    final line = <int>[];
    for (int k = 1; k < steps; k++) {
      final i =
          a + (dx * k / steps).round() + (dy * k / steps).round() * stride;
      if (cells[i] != open) continue;
      final p = global(i);
      if (reached(p % width, p ~/ width)) return null;
      cells[i] = wall;
      line.add(p);
    }
    if (line.isEmpty) return null;
    final queue = <int>[];
    void enqueue(int i) {
      if (cells[i] != open) return;
      cells[i] = 0;
      queue.add(i);
    }

    for (final p in entrances) {
      enqueue(local(p));
    }
    for (var i = 0; i < queue.length; i++) {
      final q = queue[i];
      if (rim(q)) {
        final p = global(q);
        if (!reached(p % width, p ~/ width) &&
            !boundary._isGap(p % width, p ~/ width))
          return null;
      }
      enqueue(q - 1);
      enqueue(q + 1);
      enqueue(q - stride);
      enqueue(q + stride);
    }
    return line;
  }
}
