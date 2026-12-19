part of 'sketch.dart';

extension _RetouchFilter on Sketch {
  // A bounded summed-area table gives a four-corner lookup for either a
  // moving blur window or a document-aligned mosaic cell. Read the original
  // tiles throughout one stroke so overlapping dabs never resample the effect.
  void _filterDab(Offset center, double pressure) {
    final diameter = _strokeDiameter.clamp(2.0, 192.0);
    final radius = diameter * (.22 + .78 * pressure.clamp(0, 1)) / 2;
    final left = math.max(0, (center.dx - radius).floor());
    final right = math.min(width, (center.dx + radius).ceil());
    final top = math.max(0, (center.dy - radius).floor());
    final bottom = math.min(height, (center.dy + radius).ceil());
    if (left >= right || top >= bottom) return;
    final mosaic = tool == DrawingTool.pixelate;
    final kernel = mosaic
        ? math.max(2, (diameter / 6).round())
        : math.max(1, (diameter / 10).round());
    final x0 = math.max(0, left - kernel), y0 = math.max(0, top - kernel);
    final x1 = math.min(width, right + kernel),
        y1 = math.min(height, bottom + kernel);
    final stride = (x1 - x0 + 1) * 4;
    final length = stride * (y1 - y0 + 1);
    if ((_filterSums?.length ?? 0) < length) {
      _filterSums = Uint32List(length);
    }
    final sums = _filterSums!;
    sums.fillRange(0, stride, 0);
    final layer = _paintingLayer;
    final tiles = layer.tiles;
    final original = _strokeBase!;
    for (var y = y0; y < y1; y++) {
      var i = (y - y0 + 1) * stride;
      sums.fillRange(i, i + 4, 0);
      var alpha = 0, red = 0, green = 0, blue = 0;
      for (var x = x0; x < x1;) {
        final key =
            (y ~/ Sketch.tileSize) * Sketch._stride + x ~/ Sketch.tileSize;
        final tile = original.containsKey(key) ? original[key] : tiles[key];
        var offset =
            (y % Sketch.tileSize) * Sketch.tileSize + x % Sketch.tileSize;
        final stop = math.min(x1, x + Sketch.tileSize - x % Sketch.tileSize);
        for (; x < stop; x++, offset++) {
          final c = layer.paintPixel(tile?[offset] ?? 0);
          final a = c >>> 24;
          alpha += a;
          red += ((c >> 16) & 255) * a;
          green += ((c >> 8) & 255) * a;
          blue += (c & 255) * a;
          i += 4;
          sums[i] = sums[i - stride] + alpha;
          sums[i + 1] = sums[i - stride + 1] + red;
          sums[i + 2] = sums[i - stride + 2] + green;
          sums[i + 3] = sums[i - stride + 3] + blue;
        }
      }
    }

    // A slider preview runs on a cropped sketch, but shares the same grid.
    final gridX = _dabDocumentOrigin.dx.toInt();
    final gridY = _dabDocumentOrigin.dy.toInt();
    final strength = tipOpacity;
    final photo = layer.photo != null;
    final selection = region;
    for (var y = top; y < bottom; y++) {
      final dy = y + .5 - center.dy;
      final sy = mosaic ? y - (y + gridY) % kernel : y - kernel;
      final ey = math.min(y1, mosaic ? sy + kernel : y + kernel + 1);
      final a = (math.max(y0, sy) - y0) * stride;
      final b = (ey - y0) * stride;
      for (var x = left; x < right; x++) {
        final dx = x + .5 - center.dx;
        if (dx * dx + dy * dy > radius * radius) continue;
        if (selection != null && !selection.contains(x, y)) continue;
        final sx = mosaic ? x - (x + gridX) % kernel : x - kernel;
        final ex = math.min(x1, mosaic ? sx + kernel : x + kernel + 1);
        final l = (math.max(x0, sx) - x0) * 4, r = (ex - x0) * 4;
        int sum(int c) =>
            sums[b + r + c] -
            sums[b + l + c] -
            sums[a + r + c] +
            sums[a + l + c];
        final alpha = sum(0);
        final n = ((b - a) ~/ stride) * ((r - l) ~/ 4);
        int channel(int c) => (sum(c) + (alpha >> 1)) ~/ alpha;
        final avg = (alpha + (n >> 1)) ~/ n;
        final filtered = avg == 0
            ? 0
            : (avg << 24) | (channel(1) << 16) | (channel(2) << 8) | channel(3);
        final old = _beforePixel(x, y, read(x, y));
        var value = Sketch._mixPixels(old, filtered, strength);
        if (photo) value = Sketch._preserveAlpha(old, value);
        if (old != value) _write(x, y, value);
      }
    }
  }
}
