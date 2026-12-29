part of 'sketch.dart';

extension _RetouchFilter on Sketch {
  // A bounded summed-area table gives a four-corner lookup for either a
  // moving blur window or a document-aligned mosaic cell. Read the original
  // tiles throughout one stroke so overlapping dabs never resample the effect.
  void _filterDab(Offset center, double pressure) {
    final strength = tipOpacity.clamp(0.0, 1.0);
    if (strength == 0) return;
    final diameter = _strokeDiameter.clamp(2.0, 65536.0);
    final radius =
        diameter * (.22 + .78 * pressure.clamp(0, 1)) / (2 * _dabPixelSize);
    final clip =
        region?.bounds ??
        Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
    final left = math.max(
      0,
      math.max(clip.left.floor(), (center.dx - radius).floor()),
    );
    final right = math.min(
      width,
      math.min(clip.right.ceil(), (center.dx + radius).ceil()),
    );
    final top = math.max(
      0,
      math.max(clip.top.floor(), (center.dy - radius).floor()),
    );
    final bottom = math.min(
      height,
      math.min(clip.bottom.ceil(), (center.dy + radius).ceil()),
    );
    if (left >= right || top >= bottom) return;

    // Vary the spatial scale as well as the blend. The quadratic ramp leaves
    // room for fine adjustments at the low end, even with a large footprint.
    final mosaic = tool == DrawingTool.pixelate;
    final extent = (diameter * (mosaic ? .25 : .5)).clamp(1.0, 127.0);
    final half = math.max(
      1,
      (extent * strength * strength / _dabPixelSize).round(),
    );
    final kernel = mosaic ? 2 * half + 1 : half;
    final settings = (tool, kernel, strength);
    if (_filterSettings != settings) {
      _filteredPatches.clear();
      _filterSettings = settings;
    }

    // Tile the output. Align mosaic patches to complete cells so a cell is
    // never split, and give each blur patch only its required input halo.
    final span = mosaic
        ? math.max(1, Sketch.tileSize ~/ kernel) * kernel
        : Sketch.tileSize;
    final gridX = (_dabDocumentOrigin.dx / _dabPixelSize).floor();
    final gridY = (_dabDocumentOrigin.dy / _dabPixelSize).floor();
    final startX = left - (left + gridX) % span;
    final startY = top - (top + gridY) % span;
    final r2 = radius * radius;
    for (var y = startY; y < bottom; y += span) {
      for (var x = startX; x < right; x += span) {
        final l = math.max(0, x), t = math.max(0, y);
        final r = math.min(width, x + span), b = math.min(height, y + span);
        final key = t * width + l;
        if (_filteredPatches.contains(key)) continue;
        final dx = center.dx - center.dx.clamp(l + .5, r - .5);
        final dy = center.dy - center.dy.clamp(t + .5, b - .5);
        if (dx * dx + dy * dy > r2) continue;
        final farX = math.max(
          (l + .5 - center.dx).abs(),
          (r - .5 - center.dx).abs(),
        );
        final farY = math.max(
          (t + .5 - center.dy).abs(),
          (b - .5 - center.dy).abs(),
        );
        final full = farX * farX + farY * farY <= r2;
        if (full) _filteredPatches.add(key);
        _filterPatch(
          center,
          r2,
          strength,
          mosaic,
          kernel,
          gridX,
          gridY,
          math.max(l, left),
          math.max(t, top),
          math.min(r, right),
          math.min(b, bottom),
        );
      }
    }
  }

  void _filterPatch(
    Offset center,
    double r2,
    double strength,
    bool mosaic,
    int kernel,
    int gridX,
    int gridY,
    int left,
    int top,
    int right,
    int bottom,
  ) {
    final x0 = math.max(0, left - (mosaic ? (left + gridX) % kernel : kernel));
    final y0 = math.max(0, top - (mosaic ? (top + gridY) % kernel : kernel));
    final x1 = math.min(
      width,
      right + (mosaic ? (-right - gridX) % kernel : kernel),
    );
    final y1 = math.min(
      height,
      bottom + (mosaic ? (-bottom - gridY) % kernel : kernel),
    );
    final layer = _paintingLayer;
    final tiles = layer.tiles;
    final original = _strokeBase!;
    bool hasSource() {
      for (int ty = y0 ~/ Sketch.tileSize; ty * Sketch.tileSize < y1; ty++) {
        for (int tx = x0 ~/ Sketch.tileSize; tx * Sketch.tileSize < x1; tx++) {
          final key = ty * Sketch._stride + tx;
          if ((original.containsKey(key) ? original[key] : tiles[key]) != null)
            return true;
        }
      }
      return false;
    }

    if (!hasSource()) return;
    final stride = (x1 - x0 + 1) * 4;
    final length = stride * (y1 - y0 + 1);
    if ((_filterSums?.length ?? 0) < length) {
      _filterSums = Uint32List(length);
    }
    final sums = _filterSums!;
    sums.fillRange(0, stride, 0);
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
        if (dx * dx + dy * dy > r2) continue;
        if (selection != null && !selection.contains(x, y)) continue;
        final sx = mosaic ? x - (x + gridX) % kernel : x - kernel;
        final ex = math.min(x1, mosaic ? sx + kernel : x + kernel + 1);
        final l = (math.max(x0, sx) - x0) * 4, r = (ex - x0) * 4;
        // Prefixes may wrap. Subtract modulo 2^32: a single window
        // never exceeds 255² pixels, so even 255² × 255² fits.
        int sum(int c) =>
            (sums[b + r + c] -
                sums[b + l + c] -
                sums[a + r + c] +
                sums[a + l + c]) &
            0xffffffff;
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
