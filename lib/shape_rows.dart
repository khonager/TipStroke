part of 'sketch.dart';

// The x weights of an axis-aligned smooth shape are constant for an entire
// impression. Interpolate the two neighboring source rows horizontally and
// retain them only until the next impression. Keep both multiplications and
// their addition in the same order as smoothImageAt, including clamped edges.
class _ShapeRows {
  // Grow by powers of two only when a wider clipped stamp needs it.
  // The grain grid limits this to 4096 columns or 160 KiB per sketch.
  _ShapeRows(int n) : capacity = 1 << (n - 1).bitLength;
  final int capacity;
  late final _lo = Uint32List(capacity), _hi = Uint32List(capacity);
  late final _tx = Float64List(capacity), _distance = Float64List(capacity);
  late final _even = Float64List(capacity), _odd = Float64List(capacity);
  late final _levels = Float64List(256);
  int _evenRow = -1, _oddRow = -1;

  Float64List _horizontal(
    Uint8List image,
    int width,
    int row,
    int first,
    int n,
  ) {
    final Float64List result;
    if (row.isEven) {
      result = _even;
      if (row == _evenRow) return result;
      _evenRow = row;
    } else {
      result = _odd;
      if (row == _oddRow) return result;
      _oddRow = row;
    }
    final start = row * width;
    for (int x = first; x < n; x++) {
      final t = _tx[x];
      result[x] = image[start + _lo[x]] * (1 - t) + image[start + _hi[x]] * t;
    }
    return result;
  }

  void paint(
    Sketch doc,
    Map<int, Uint32List> tiles,
    Uint8List image,
    int width,
    int height,
    _GrainTreatment grain,
    _GrainGrid grid,
    double cx,
    double cy,
    double wide,
    double minor,
    double radius,
    int reflection,
    int left,
    int top,
    int right,
    int bottom,
    double base,
    double opacity,
    double gradation,
    int pigment,
    _DabSlice? cursor,
    bool Function()? deadline,
  ) {
    const tileSize = Sketch.tileSize;
    final stride = Sketch._stride, full = base * opacity;
    final samples = grain.tile.samples, smooth = grain.tile.smooth;
    final n = right - left;
    // For nearest Multiply the contrast-adjusted grain has only 256
    // possible values. Keep both products in their original order.
    final levels = !smooth && grain.mode == 1 && tiles is _LeasedInk
        ? _levels
        : null;
    if (levels != null) {
      for (var i = 0; i < 256; i++) {
        levels[i] = Sketch._unit(i / 255 * grain.contrast + grain.bias);
      }
    }
    final depth = grain.depth;
    _evenRow = _oddRow = -1;
    int first = left, last = right;
    for (int k = 0; k < n; k++) {
      final u = (left + k + .5 - cx) / wide;
      if (u < -1) {
        first++;
        continue;
      }
      if (u > 1) {
        last = left + k;
        break;
      }
      _distance[k] = u.abs();
      final x = ((reflection.isOdd ? -u : u) + 1) * .5 * width - .5;
      final i = x.floor();
      _lo[k] = i.clamp(0, width - 1);
      _hi[k] = (i + 1).clamp(0, width - 1);
      _tx[k] = x - i;
    }

    for (int y = cursor?.row ?? top; y < bottom; y++) {
      if (cursor != null && doc._pauseRow(cursor, y, deadline)) return;
      final dy = y + .5 - cy;
      final v = dy / minor;
      if (v.abs() > 1) continue;
      final source = ((reflection >= 2 ? -v : v) + 1) * .5 * height - .5;
      final r = source.floor(), ty = source - r;
      final a = _horizontal(
        image,
        width,
        r.clamp(0, height - 1),
        first - left,
        last - left,
      );
      final b = _horizontal(
        image,
        width,
        (r + 1).clamp(0, height - 1),
        first - left,
        last - left,
      );
      final vAbs = v.abs();
      final falloff = 1 - gradation * (v + 1) * .5;
      grid.row(grain, y, dy);
      final row = (y % tileSize) * tileSize;
      final line = (y ~/ tileSize) * stride;
      for (int start = first; start < last;) {
        final col = start ~/ tileSize;
        final key = line + col, end = math.min(last, (col + 1) * tileSize);
        final offset = row - col * tileSize;
        var tile = tiles[key];
        bool changed = false;
        for (int x = start; x < end; x++) {
          final j = offset + x;
          final old = tile?[j] ?? 0;
          if (old == pigment) continue;
          final k = x - left;
          final shape = (a[k] * (1 - ty) + b[k] * ty) / 255;
          if (shape == 0) continue;
          final double mask;
          if (levels == null) {
            mask = grain.combine(shape, grid.sample(k, samples, smooth));
          } else {
            final g = levels[samples[grid._top + grid._left[k]]];
            mask = shape + depth * (shape * g - shape);
          }
          if (mask == 0) continue;
          final rim = (1 - math.max(_distance[k], vAbs)) * radius + .5;
          var amount = (rim >= 1 ? full : rim * base * opacity) * mask;
          if (gradation > 0) amount *= falloff;
          if (amount <= 0) continue;
          final value = Sketch._sourceOver(old, pigment, Sketch._unit(amount));
          if (old == value) continue;
          if (!changed) {
            tile = doc._writableStrokeTile(tiles, key, tile);
            changed = true;
          }
          tile![j] = value;
        }
        if (changed) doc._touch(key);
        start = end;
      }
    }
  }
}
