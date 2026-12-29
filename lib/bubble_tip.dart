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
    final finish = brush.finish;
    final pigment = color;
    final soap = brush.style == TipStyle.soap;
    final rotation = _lightRotation + (finish?.angle ?? 0) * math.pi / 180;
    final c = math.cos(rotation), s = math.sin(rotation);
    final dark = finish == null
        ? pigment
        : finish.rimColor ?? Sketch.blend(pigment, 0xff081025, .6);
    final centerLight = .48 + .39 * (finish?.curve ?? 0);
    final falloff = 1 / (.035 + .36 * (finish?.width ?? 0));
    final lightX = .86 * c - .51 * s, lightY = .86 * s + .51 * c;
    // A cool outer edge and a white reflection stay visible over both white
    // and black paper. Keep the chosen color in the translucent film.
    final rim = soap ? Sketch.blend(pigment, 0xff162442, .48) : pigment;
    final shine = soap ? Sketch.blend(pigment, 0xfffcffff, .93) : pigment;
    final mask = _glassDepth ??= {};
    final layer = _paintingLayer;
    final tiles = layer.tiles;
    final direct =
        !_inside &&
        !layer.locked &&
        !layer.alphaLocked &&
        layer.linkedColor == null &&
        !hasReferenceLayer &&
        _strokeBase != null;
    final baseTiles = _strokeBase;
    for (var copy = 0; copy < (shape == null ? aids.mirrorCopies : 1); copy++) {
      final a = copy == 0 ? from : aids.copyPoint(from, copy, documentSize);
      final b = copy == 0 ? to : aids.copyPoint(to, copy, documentSize);
      _desk?.band(documentSize, a, b, r0, r1);
      final delta = b - a;
      final length2 = delta.distanceSquared;
      final dr = r1 - r0;
      final constantOpacity = p0 == p1 || brush.minOpacity == 1
          ? brush.opacityAt(p0)
          : null;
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
        // Original color, depth mask and writable tile are shared by
        // every pixel in a row fragment. Publish one dirty mark per run.
        for (var start = left; start < right;) {
          final stop = math.min(
            right,
            start + Sketch.tileSize - start % Sketch.tileSize,
          );
          final key =
              (y ~/ Sketch.tileSize) * Sketch._stride +
              start ~/ Sketch.tileSize;
          final row =
              (y % Sketch.tileSize) * Sketch.tileSize -
              (start ~/ Sketch.tileSize) * Sketch.tileSize;
          var depths = mask[key];
          var tile = tiles[key];
          final original = direct && baseTiles!.containsKey(key)
              ? baseTiles[key]
              : tile;
          var changed = false;
          for (var x = start; x < stop; x++) {
            final dx = x + .5 - a.dx;
            // Minimize distance divided by the changing radius. Projecting
            // onto the axis alone leaves old end caps at pressure changes.
            final dot = dx * delta.dx + dy * delta.dy;
            final double t;
            if (length2 == 0) {
              t = 0;
            } else if (dr == 0) {
              t = (dot / length2).clamp(0.0, 1.0);
            } else {
              final k = (r0 + .5) * length2 + dr * dot;
              final d2 = dx * dx + dy * dy;
              t = k > 0
                  ? (((r0 + .5) * dot + dr * d2) / k).clamp(0.0, 1.0)
                  : (d2 - 2 * dot + length2) * (r0 + .5) * (r0 + .5) <
                        d2 * (r1 + .5) * (r1 + .5)
                  ? 1
                  : 0;
            }
            final r = r0 + (r1 - r0) * t;
            final u = dx - delta.dx * t, v = dy - delta.dy * t;
            final d = math.sqrt(u * u + v * v);
            if (d >= r + .5 || selection != null && !selection.contains(x, y))
              continue;
            final index = row + x;
            depths ??= mask[key] = Uint16List(Sketch.tilePixels);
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
                (u * lightX + v * lightY) /
                math.max(.001, d);
            final keyLight = (-normal).clamp(0.0, 1.0);
            final backLight = normal.clamp(0.0, 1.0);
            final opacity =
                constantOpacity ?? brush.opacityAt(p0 + (p1 - p0) * t);
            final old = direct
                ? (original?[index] ?? 0)
                : _beforePixel(x, y, read(x, y));
            final int result;
            if (finish != null) {
              final border = (1 - (radial - .945).abs() * 10).clamp(0.0, 1.0);
              final stripe = (1 - (radial - centerLight).abs() * falloff).clamp(0.0, 1.0);
              final glint = (1 - (radial - .83).abs() * falloff * 1.8).clamp(0.0, 1.0);
              final shade = finish.rim * border;
              final body = _inkOver(old, shade == 0 ? pigment : Sketch.blend(pigment, dark, shade),
                  edge * opacity * (finish.body + (1 - finish.body) * shade));
              final light = stripe * stripe * keyLight + glint * backLight;
              result = light == 0 ? body : _inkOver(body, finish.highlightColor ?? 0xffffffff,
                  light * finish.shine * edge * opacity);
            } else if (soap) {
              final border = (1 - (radial - .953).abs() * 12).clamp(0.0, 1.0);
              final reflection = (1 - (radial - .77).abs() * 6).clamp(0.0, 1.0);
              final glint = (1 - (radial - .86).abs() * 13).clamp(0.0, 1.0);
              final light = (reflection * keyLight + glint * backLight).clamp(
                0.0,
                1.0,
              );
              final shoulder = (1 - (radial - .76).abs() * 3.2).clamp(0.0, 1.0);
              final base =
                  .018 +
                  (.14 + .26 * backLight) * shoulder * shoulder +
                  .62 * border;
              final tint = _inkOver(
                old,
                border > 0 ? Sketch.blend(pigment, rim, border) : pigment,
                base * edge * opacity,
              );
              result = light == 0
                  ? tint
                  : _inkOver(tint, shine, light * edge * opacity);
            } else {
              final broad = (1 - (radial - .76).abs() * 4.6).clamp(0.0, 1.0);
              final sharp = (1 - (radial - .81).abs() * 7).clamp(0.0, 1.0);
              final lip = (1 - (radial - .97).abs() * 18).clamp(0.0, 1.0);
              final film =
                  (.025 +
                          .26 * lip +
                          .93 * broad * keyLight +
                          1.55 * sharp * backLight)
                      .clamp(0.0, 1.0);
              final amount = (preview ? .72 : film) * edge * opacity;
              result = _inkOver(old, pigment, amount);
            }
            if (!direct) {
              _write(x, y, result);
            } else if ((tile?[index] ?? 0) != result) {
              if (!changed) {
                tile = _writableStrokeTile(tiles, key, tile);
                changed = true;
              }
              tile![index] = result;
            }
          }
          if (changed) _touch(key);
          start = stop;
        }
      }
    }
  }
}
