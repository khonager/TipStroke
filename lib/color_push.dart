part of 'sketch.dart';

extension ColorPushStroke on Sketch {
  bool beginColorPush(Offset point) {
    cancel();
    final layer = _layers[_active];
    if (!point.isFinite ||
        !layer.shown ||
        layer.locked ||
        layer.strength <= 0 ||
        (layer.photo != null &&
            photoAtFrame(_active, _selectedFrame)?.coverageOnly != false) ||
        !_hasActiveCel)
      return false;
    _pushPoint = point;
    _before = {};
    return true;
  }

  /// One display-frame sample, using the same bounded inverse warp as the native tool.
  /// Sampling the immutable patch prevents each modified pixel from feeding the next.
  bool updateColorPush(
    Offset point, {
    required double diameter,
    required double strength,
  }) {
    final from = _pushPoint, before = _before;
    if (from == null ||
        before == null ||
        !point.isFinite ||
        !diameter.isFinite ||
        !strength.isFinite)
      return false;
    _pushPoint = point;
    final delta = point - from, distance = delta.distance;
    if (distance == 0 || !distance.isFinite || strength <= 0) return false;
    final radius = diameter.clamp(2, 192) * .5;
    final left = math.max(0, (point.dx - radius).floor()),
        top = math.max(0, (point.dy - radius).floor());
    final right = math.min(width, (point.dx + radius).ceil()),
        bottom = math.min(height, (point.dy + radius).ceil());
    if (left >= right || top >= bottom) return false;
    final margin = (radius * .5).ceil() + 2;
    final sourceLeft = left - margin, sourceTop = top - margin;
    final patchWidth = right - left + margin * 2,
        patchHeight = bottom - top + margin * 2;
    final length = patchWidth * patchHeight;
    final Uint32List patch;
    if (_pushBuffer == null || _pushBuffer!.length < length) {
      patch = _pushBuffer = Uint32List(length);
    } else {
      patch = _pushBuffer!;
      patch.fillRange(0, length, 0);
    }

    final tiles = _layers[_active].tiles;
    if (tiles.isEmpty) return false;
    bool hasSource = false;
    final sourceRight = math.min(width, sourceLeft + patchWidth),
        sourceBottom = math.min(height, sourceTop + patchHeight);
    for (
      int ty = math.max(0, sourceTop) ~/ Sketch.tileSize;
      ty * Sketch.tileSize < sourceBottom;
      ty++
    ) {
      final tileY = ty * Sketch.tileSize;
      for (
        int tx = math.max(0, sourceLeft) ~/ Sketch.tileSize;
        tx * Sketch.tileSize < sourceRight;
        tx++
      ) {
        final tile = tiles[ty * Sketch._stride + tx];
        if (tile == null) continue;
        hasSource = true;
        final tileX = tx * Sketch.tileSize, x = math.max(tileX, sourceLeft);
        final count = math.min(tileX + Sketch.tileSize, sourceRight) - x;
        for (
          int y = math.max(tileY, sourceTop);
          y < math.min(tileY + Sketch.tileSize, sourceBottom);
          y++
        ) {
          final destination = (y - sourceTop) * patchWidth + x - sourceLeft;
          patch.setRange(
            destination,
            destination + count,
            tile,
            (y - tileY) * Sketch.tileSize + x - tileX,
          );
        }
      }
    }

    if (!hasSource) return false;
    final keepAlpha = _layers[_active].alphaLocked || _layers[_active].photo != null;
    final displacement =
        delta * (strength.clamp(0, 1) * math.min(1.0, radius * .5 / distance));
    final radiusSquared = radius * radius;
    final dirty = <int>{};
    for (int y = top; y < bottom; y++) {
      final dy = y - point.dy;
      for (int x = left; x < right; x++) {
        final dx = x - point.dx, d2 = dx * dx + dy * dy;
        if (d2 >= radiusSquared || !selectionContains(x, y)) continue;
        final edge = 1 - d2 / radiusSquared, falloff = edge * edge;
        final sx = x - sourceLeft - displacement.dx * falloff,
            sy = y - sourceTop - displacement.dy * falloff;
        final old = patch[(y - sourceTop) * patchWidth + x - sourceLeft];
        var value = _samplePush(patch, patchWidth, sx, sy);
        if (keepAlpha) {
          if ((old >>> 24) == 0 || (value >>> 24) == 0) continue;
          value = (old & 0xff000000) | (value & 0xffffff);
        }
        if (value == old) continue;
        final key =
            (y ~/ Sketch.tileSize) * Sketch._stride + x ~/ Sketch.tileSize;
        var tile = tiles[key];
        if (!before.containsKey(key)) {
          before[key] = tile;
          tile = tiles[key] = tile == null
              ? Uint32List(Sketch.tilePixels)
              : Uint32List.fromList(tile);
        }
        tile![(y % Sketch.tileSize) * Sketch.tileSize + x % Sketch.tileSize] =
            value;
        dirty.add(key);
      }
    }
    for (final key in dirty) {
      _touch(key);
    }
    return dirty.isNotEmpty;
  }
}

/// Straight ARGB storage is interpolated in premultiplied-alpha space to keep
/// a saturated edge saturated as it moves into transparent pixels.
int _samplePush(Uint32List patch, int stride, double sx, double sy) {
  final ix = sx.floor(), iy = sy.floor(), tx = sx - ix, ty = sy - iy;
  double alpha = 0, red = 0, green = 0, blue = 0;
  for (int row = 0; row < 2; row++) {
    final wy = row == 0 ? 1 - ty : ty;
    for (int column = 0; column < 2; column++) {
      final c = patch[(iy + row) * stride + ix + column];
      final a = (c >>> 24) * wy * (column == 0 ? 1 - tx : tx);
      alpha += a;
      red += ((c >>> 16) & 255) * a;
      green += ((c >>> 8) & 255) * a;
      blue += (c & 255) * a;
    }
  }
  if (alpha < .5) return 0;
  return (alpha.round() << 24) |
      ((red / alpha).round() << 16) |
      ((green / alpha).round() << 8) |
      (blue / alpha).round();
}
