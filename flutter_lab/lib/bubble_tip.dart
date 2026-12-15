part of 'sketch.dart';

extension _BubbleStroke on Sketch {
  void _closeBubble() {
    final points = _bubbleOutline;
    if (points == null) return;
    _bubbleOutline = null;
    final brush = activeBrush!;
    if (points.length == 1) {
      _bubbleSegment(brush, points.first, points.first, _pressure, _pressure);
      return;
    }
    final extent = PixelSelection.extent(points);
    if (points.length < 3 || extent.shortestSide < 1) return;
    // Replace the provisional contour in the same undo transaction.
    _restorePixelLine();
    _glassDepth = null;
    final band = math
        .min(_strokeDiameter / _dabPixelSize * .34, extent.shortestSide * .46)
        .clamp(1.0, 64.0);
    for (var copy = 0; copy < aids.mirrorCopies; copy++) {
      final loop = copy == 0
          ? points
          : [for (final p in points) aids.copyPoint(p, copy, documentSize)];
      final shape = PixelSelection.polygon(loop, Offset.zero & documentSize);
      if (shape == null) continue;
      final bounds = shape.bounds;
      final pigment = color;
      final selection = region;
      final layer = _paintingLayer;
      final fast =
          selection == null &&
          !_inside &&
          !layer.alphaLocked &&
          !hasReferenceLayer;
      final opacity = brush.opacity * .025;
      final clear = Sketch.blend(0, pigment, opacity);
      for (int y = bounds.top.toInt(); y < bounds.bottom; y++) {
        final crossings = shape.polygonCrossings(y);
        for (int i = 0; i + 1 < crossings.length; i += 2) {
          final left = (crossings[i] - .5).ceil().clamp(0, width);
          final right = (crossings[i + 1] - .5).ceil().clamp(0, width);
          if (fast) {
            _fillStrokeSpan(
              layer.tiles,
              y,
              left,
              right,
              clear,
              _strokeBase,
              opacity,
            );
          } else {
            for (var x = left; x < right; x++) {
              if (selection != null && !selection.contains(x, y)) continue;
              _write(
                x,
                y,
                _inkOver(_beforePixel(x, y, read(x, y)), pigment, opacity),
              );
            }
          }
        }
      }
      var last = loop.last;
      for (final p in loop) {
        _bubbleSegment(brush, last, p, 1, 1, shape: shape, band: band);
        last = p;
      }
    }
  }

  // Retain the deepest point inside the swept tip, not the darkest pigment.
  // A new segment can therefore replace the old end cap with clear film.
  void _bubbleSegment(
    LibraryBrush brush,
    Offset from,
    Offset to,
    double p0,
    double p1, {
    PixelSelection? shape,
    double? band,
  }) {
    final preview = _bubbleOutline != null;
    final diameter = _strokeDiameter / _dabPixelSize;
    final taper = brush.widthAtSpeed(strokeSpeed, _strokeDiameter);
    double radius(double p) =>
        band ??
        (preview
            ? 1.0
            : math.max(.75, diameter * taper * brush.widthAt(p) / 2));
    final r0 = radius(p0), r1 = radius(p1);
    final padding = math.max(r0, r1) + .5;
    final selection = region;
    final pigment = color;
    final mask = _glassDepth ??= {};
    for (var copy = 0; copy < (shape == null ? aids.mirrorCopies : 1); copy++) {
      final a = copy == 0 ? from : aids.copyPoint(from, copy, documentSize);
      final b = copy == 0 ? to : aids.copyPoint(to, copy, documentSize);
      final delta = b - a;
      final length2 = delta.distanceSquared;
      final top = math.max(0, (math.min(a.dy, b.dy) - padding).floor());
      final bottom = math.min(height, (math.max(a.dy, b.dy) + padding).ceil());
      // Clip long diagonal sweeps to the relevant portion of each scanline.
      for (var y = top; y < bottom; y++) {
        final dy = y + .5 - a.dy;
        final t0 = delta.dy == 0
            ? 0.0
            : ((dy - padding) / delta.dy).clamp(0.0, 1.0);
        final t1 = delta.dy == 0
            ? 1.0
            : ((dy + padding) / delta.dy).clamp(0.0, 1.0);
        final x0 = a.dx + t0 * delta.dx, x1 = a.dx + t1 * delta.dx;
        var left = math.max(0, (math.min(x0, x1) - padding).floor());
        var right = math.min(width, (math.max(x0, x1) + padding).ceil());
        // Most scanlines have just one interior span. Clip before computing
        // distances and tile addresses, and only test holes for complex rows.
        final spans = shape?.polygonCrossings(y);
        if (spans != null) {
          if (spans.length < 2) continue;
          left = math.max(left, (spans.first - .5).ceil());
          right = math.min(right, (spans.last - .5).ceil());
        }
        for (var x = left; x < right; x++) {
          final dx = x + .5 - a.dx;
          final t = length2 == 0
              ? 0.0
              : ((dx * delta.dx + dy * delta.dy) / length2).clamp(0.0, 1.0);
          final r = r0 + (r1 - r0) * t;
          final u = dx - delta.dx * t, v = dy - delta.dy * t;
          final d = math.sqrt(u * u + v * v);
          if (d >= r + .5 || selection != null && !selection.contains(x, y))
            continue;
          final key =
              (y ~/ Sketch.tileSize) * Sketch._stride + x ~/ Sketch.tileSize;
          final index =
              (y % Sketch.tileSize) * Sketch.tileSize + x % Sketch.tileSize;
          final depths = mask[key] ??= Uint16List(Sketch.tilePixels);
          final depth = 1 + ((1 - d / (r + .5)) * 65534).round();
          if (depth <= depths[index]) continue;
          if (spans != null && spans.length > 2 && !shape!.contains(x, y))
            continue;
          depths[index] = depth;
          final radial = shape == null
              ? (d / r).clamp(0.0, 1.0)
              : 1 - (d / r).clamp(0.0, 1.0);
          final edge = shape == null ? (r + .5 - d).clamp(0.0, 1.0) : 1.0;
          // Broad reflected light at upper left, a tighter caustic opposite.
          final normal =
              (shape == null ? 1 : -1) *
              (u * .86 + v * .51) /
              math.max(.001, d);
          final keyLight = (-normal).clamp(0.0, 1.0);
          final backLight = normal.clamp(0.0, 1.0);
          final broad = (1 - (radial - .76).abs() * 4.6).clamp(0.0, 1.0);
          final sharp = (1 - (radial - .81).abs() * 7).clamp(0.0, 1.0);
          final lip = (1 - (radial - .97).abs() * 18).clamp(0.0, 1.0);
          final film =
              (.025 +
                      .26 * lip +
                      .93 * broad * keyLight +
                      1.55 * sharp * backLight)
                  .clamp(0.0, 1.0);
          final amount =
              (preview ? .72 : film) *
              edge *
              brush.opacityAt(p0 + (p1 - p0) * t);
          final old = _beforePixel(x, y, read(x, y));
          _write(x, y, _inkOver(old, pigment, amount));
        }
      }
    }
  }
}
