part of 'sketch.dart';

typedef _Contact = ({double radius, double opacity});

extension _ContinuousStroke on Sketch {
  // Keep the actual last contact. Speed, pressure, tilt and even the size
  // slider can change between input samples.
  void _connectTip(
    LibraryBrush brush,
    Offset from,
    Offset to,
    double pressure,
    double tilt, {
    bool first = false,
  }) {
    final scale = 1 + brush.tiltSize * (tilt / 1.2).clamp(0, 1);
    final diameter =
        _strokeDiameter *
        scale *
        brush.widthAt(pressure) *
        brush.widthAtSpeed(
          strokeSpeed,
          _strokeDiameter,
          erasing: tool == DrawingTool.eraser,
        );
    final end = (
      radius: math.max(.75, diameter * .5) / _dabPixelSize,
      opacity: brush.opacityAt(pressure) * brush.flow,
    );
    final start = first ? end : _lastContact;
    _lastContact = end;
    void paint() {
      final grain = brush.stampGrain?.filteredForPreview(_dabPixelSize);
      final copies = _imageErase == null ? aids.mirrorCopies : 1;
      for (var copy = 0; copy < copies; copy++) {
        final a = copy == 0 ? from : aids.copyPoint(from, copy, documentSize);
        final b = copy == 0 ? to : aids.copyPoint(to, copy, documentSize);
        _sweep(
          a,
          b,
          start,
          end,
          brush.edgeHardness,
          brush.inkTexture == 'SOFT',
          grain,
          grain == null ? null : _textureFrame(brush, copy),
          _tipPigment(
            brush,
            pressure,
            first ? 0 : (_pathTravel + _pathLength) * _dabPixelSize,
            color,
          ),
        );
      }
    }

    if (_eraseTargets != null) {
      _forEraseTargets(paint);
    } else {
      paint();
    }
  }

  void _sweep(
    Offset a,
    Offset b,
    _Contact start,
    _Contact end,
    double hardness,
    bool gaussian,
    StampGrainTile? texture,
    _TextureFrame? frame,
    int pigment,
  ) {
    final r0 = start.radius, r1 = end.radius, dr = r1 - r0;
    final radius = math.max(r0, r1) + .5;
    final dx = b.dx - a.dx, dy = b.dy - a.dy;
    final length2 = dx * dx + dy * dy;
    final desk = _desk;
    if (desk != null) {
      if (!gaussian && hardness == 1) {
        desk.band(documentSize, a, b, r0, r1);
      } else if (math.min(a.dx, b.dx) < radius ||
          math.min(a.dy, b.dy) < radius ||
          math.max(a.dx, b.dx) + radius > width ||
          math.max(a.dy, b.dy) + radius > height) {
        // Only the transient off-page preview needs discrete gradients.
        final step = math.max(.65, math.min(r0, r1) * .1);
        final count = (math.sqrt(length2) / step).ceil().clamp(1, 2048);
        for (var i = 1; i <= count; i++) {
          final t = i / count, r = r0 + dr * t;
          final p = Offset.lerp(a, b, t)!;
          if (p.dx >= r &&
              p.dy >= r &&
              p.dx + r <= width &&
              p.dy + r <= height) {
            continue;
          }
          desk.softDab(
            p,
            r,
            r,
            0,
            hardness: hardness,
            gaussian: gaussian,
            amount: lerpDouble(start.opacity, end.opacity, t)!,
            buildupInk: null,
          );
        }
      }
    }
    final maxAlpha = (math.max(start.opacity, end.opacity) * 255).round();
    if (maxAlpha == 0) return;
    final layer = _paintingLayer;
    final tiles = layer.tiles;
    final direct =
        !_inside &&
        !layer.locked &&
        !layer.alphaLocked &&
        layer.linkedColor == null &&
        !_layers.any((l) => l.reference);
    final erasing = tool == DrawingTool.eraser;
    final mask = _inkCoverage, base = _strokeBase!;
    // A standalone photo mask uses a one-pixel scratch document.
    final w = _photoMask?.width ?? width, h = _photoMask?.height ?? height;
    final selection = region;
    final firstRow = math.max(0, (math.min(a.dy, b.dy) - radius).floor());
    final lastRow = math.min(h, (math.max(a.dy, b.dy) + radius).ceil());
    // Minimize distance to the edge of a disk with linearly changing
    // radius. If the smaller disk is inside the larger one, use the latter.
    final contained = length2 <= dr * dr;
    final slope = contained ? 0.0 : dr / math.sqrt(length2 - dr * dr);
    final inv = contained ? 0.0 : 1 / length2;
    final delta = end.opacity - start.opacity;
    for (int y = firstRow; y < lastRow; y++) {
      final sy = y + .5 - a.dy;
      // Clip long diagonals to a narrow strip on each row.
      var lo = 0.0, hi = 1.0;
      if (dy != 0) {
        final t0 = (sy - radius) / dy, t1 = (sy + radius) / dy;
        lo = math.max(0.0, math.min(t0, t1));
        hi = math.min(1.0, math.max(t0, t1));
        if (hi < lo) continue;
      }
      final x0 = a.dx + lo * dx, x1 = a.dx + hi * dx;
      var left = math.max(0, (math.min(x0, x1) - radius).floor());
      var right = math.min(w, (math.max(x0, x1) + radius).ceil());
      // The trailing half of a uniform stroke is already covered by the
      // previous endpoint. Skip those spans before fetching tile data.
      if (dr == 0 && delta == 0 && length2 > 0) {
        if (dx == 0) {
          if (sy * dy <= 0) continue;
        } else {
          final cut = a.dx - .5 - sy * dy / dx;
          if (dx > 0) {
            left = math.max(left, cut.floor());
          } else {
            right = math.min(right, cut.ceil() + 1);
          }
        }
      }
      for (int x = left; x < right;) {
        final key =
            (y ~/ Sketch.tileSize) * Sketch._stride + x ~/ Sketch.tileSize;
        final stop = math.min(right, x + Sketch.tileSize - x % Sketch.tileSize);
        var index =
            (y % Sketch.tileSize) * Sketch.tileSize + x % Sketch.tileSize;
        var tile = tiles[key];
        final original = base.containsKey(key) ? base[key] : tile;
        var painted = mask?[key];
        var changed = false;
        for (; x < stop; x++, index++) {
          final previous = painted?[index] ?? 0;
          if (previous >= maxAlpha ||
              selection != null && !selection.contains(x, y)) {
            continue;
          }
          final sx = x + .5 - a.dx;
          final dot = sx * dx + sy * dy;
          final t = contained
              ? (dr < 0 ? 0.0 : 1.0)
              : ((dot + slope * (sx * dy - sy * dx).abs()) * inv).clamp(
                  0.0,
                  1.0,
                );
          final ox = sx - t * dx, oy = sy - t * dy;
          final distance2 = ox * ox + oy * oy;
          final r = r0 + dr * t;
          if (distance2 >= (r + .5) * (r + .5)) continue;
          final d = math.sqrt(distance2);
          var amount =
              (start.opacity + delta * t) * (r + .5 - d).clamp(0.0, 1.0);
          if (gaussian) {
            if (d >= r) continue;
            const tail = .006737946999085467;
            amount *= (math.exp(-5 * distance2 / (r * r)) - tail) / (1 - tail);
          } else if (hardness < 1 && d > r * hardness) {
            if (d >= r) continue;
            final f = (r - d) / (r * (1 - hardness));
            amount *= f * f;
          }
          if (texture != null) {
            final px = x * _dabPixelSize + _dabDocumentOrigin.dx;
            final py = y * _dabPixelSize + _dabDocumentOrigin.dy;
            amount *= frame?.sample(texture, px, py) ?? texture.sample(px, py);
          }
          final level = (255 * amount).round();
          if (level <= previous) continue;
          if (erasing) {
            _eraseAt(x, y, amount, accumulate: false);
            continue;
          }
          painted ??= mask![key] = Uint8List(Sketch.tilePixels);
          painted[index] = level;
          final src = original?[index] ?? 0;
          final value =
              _evenPaint?.over(key, index, original, pigment, level, _inside) ??
              _inkOver(src, pigment, level / 255);
          if (!direct) {
            _write(x, y, value);
          } else if (value != (tile?[index] ?? 0)) {
            if (!changed) {
              tile = _writableStrokeTile(tiles, key, tile);
              changed = true;
            }
            tile![index] = value;
          }
        }
        if (changed) _touch(key);
      }
    }
  }
}
