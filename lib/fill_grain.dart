part of 'sketch.dart';

/// Reconstruct connectivity from raster pixels, including imported and
/// reopened artwork. Only the temporary boundary sees the joined marks.
class _FillGrain {
  _FillGrain(this.pixels, this.extent);
  final Uint8List pixels;
  final int extent;
  static const _period = 16;
  static const _range = 22;
  // Two repeat intervals, local maximum window and half a blank run.
  static const margin = 2 * _period + _range + _period ~/ 2;

  Uint8List? join(int halo) {
    final pitch = _repeats();
    final dither = _checkerboard(pitch);
    if (pitch == null && dither == null) return null;
    final joins = dither ?? Uint8List(pixels.length);
    if (pitch != null) {
      _spread(pitch);
      _joinRuns(pitch, joins);
    }
    const side = Sketch.tileSize;
    final bits = Uint8List(Sketch.tilePixels ~/ 8);
    for (var i = 0; i < pixels.length; i++) {
      if (joins[i] == 0) continue;
      pixels[i] = 1;
      final x = i % extent - halo, y = i ~/ extent - halo;
      if (x < 0 || x >= side || y < 0 || y >= side) continue;
      final bit = y * side + x;
      bits[bit >> 3] |= 1 << (bit & 7);
    }

    return bits;
  }

  // Record the repeat distance between successive short blank runs.
  Uint8List? _repeats() {
    Uint8List? pitch;
    for (final horizontal in [true, false]) {
      final step = horizontal ? 1 : extent;
      for (var row = 0; row < extent; row++) {
        final origin = horizontal ? row * extent : row;
        var end = -1, previous = -1, lastGap = 0, start = -1, lastPeriod = 0;
        for (var i = 0; i < extent; i++) {
          if (pixels[origin + i * step] == 0) continue;
          final n = i - end - 1;
          final period = i - start;
          if (previous >= 0 &&
              n > 0 &&
              n == lastGap &&
              period <= _period &&
              lastPeriod <= _period &&
              period - n <= 12) {
            pitch ??= Uint8List(pixels.length);
            for (var j = previous; j <= i; j++) {
              final p = origin + j * step;
              pitch[p] = math.max(pitch[p], period);
            }
          }
          if (n > 0) {
            previous = end;
            lastGap = n;
            lastPeriod = period;
            start = i;
          }
          end = i;
        }
      }
    }

    return pitch;
  }

  Uint8List? _checkerboard(Uint8List? pitch) {
    // One-pixel dither turns can have no horizontal or vertical repeats.
    // Link nearby checkerboard samples only when their neighborhood shows
    // both the parity pattern and a non-diagonal run.
    bool isolated(int p) =>
        pixels[p] != 0 &&
        pixels[p - 1] +
                pixels[p + 1] +
                pixels[p - extent] +
                pixels[p + extent] ==
            0;
    const reach = 14;
    Uint8List? dither;
    for (int y = reach + 1; y < extent - reach - 1; y++) {
      for (int x = reach + 1; x < extent - reach - 1; x++) {
        final a = y * extent + x;
        if (!isolated(a)) continue;
        if (pixels[a - extent - 1] +
                pixels[a - extent + 1] +
                pixels[a + extent - 1] +
                pixels[a + extent + 1] >=
            2)
          continue;
        if (pitch != null && pitch[a] == 2) continue;
        var count = 0;
        bool pattern = false;
        final nearby = <int>[];
        scan:
        for (var v = -reach; v <= reach; v++) {
          for (var u = -reach; u <= reach; u++) {
            final b = a + v * extent + u;
            if (pixels[b] == 0 || b == a) continue;
            if ((u + v).isOdd || ++count > 24) {
              pattern = false;
              break scan;
            }
            if (u.abs() != v.abs()) pattern = true;
            nearby.add(b);
          }
        }
        if (!pattern || count < 3) continue;
        for (final b in nearby) {
          final dx = b % extent - x, dy = b ~/ extent - y;
          final n = math.max(dx.abs(), dy.abs());
          if (n < 2) continue;
          // Do not jump over a closer sample along the same stroke.
          if (nearby.any((p) {
            if (p == b) return false;
            final u = p % extent - x, v = p ~/ extent - y;
            return u * (u - dx) + v * (v - dy) <= 0;
          }))
            continue;
          dither ??= Uint8List(pixels.length);
          for (int k = 1; k < n; k++) {
            dither[a + (dx * k / n).round() + (dy * k / n).round() * extent] =
                1;
          }
        }
      }
    }

    return dither;
  }

  // A sliding maximum carries evidence into a nearby bend or clipped
  // dot, while leaving unrelated areas of the tile alone.
  void _spread(Uint8List pitch) {
    const range = _range;
    final window = Int32List(extent);
    final original = Uint8List(extent);
    for (final step in [1, extent]) {
      for (int row = 0; row < extent; row++) {
        final origin = step == 1 ? row * extent : row;
        var front = 0, back = 0;
        for (var j = 0; j < extent + range; j++) {
          if (j < extent) {
            original[j] = pitch[origin + j * step];
            while (front < back && original[window[back - 1]] <= original[j])
              back--;
            window[back++] = j;
          }
          if (window[front] < j - 2 * range) front++;
          if (j >= range)
            pitch[origin + (j - range) * step] = original[window[front]];
        }
      }
    }
  }

  void _joinRuns(Uint8List pitch, Uint8List joins) {
    for (final horizontal in [true, false]) {
      final step = horizontal ? 1 : extent;
      for (var row = 0; row < extent; row++) {
        final origin = horizontal ? row * extent : row;
        int end = -1;
        for (var i = 0; i < extent; i++) {
          if (pixels[origin + i * step] == 0) continue;
          final n = i - end - 1;
          if (end >= 0 &&
              n > 0 &&
              n < _period &&
              n < pitch[origin + ((end + i) ~/ 2) * step]) {
            for (int j = end + 1; j < i; j++) joins[origin + j * step] = 1;
          }
          end = i;
        }
      }
    }
  }
}
