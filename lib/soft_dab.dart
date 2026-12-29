part of 'sketch.dart';

extension _SoftDab on Sketch {
  // A circular airbrush stores maximum coverage, while a Gaussian ink
  // particle builds up with every pass. Only the former can skip overlap.
  void _softDab(
    Offset center,
    double radius,
    double opacity,
    double hardness,
    int pigment,
    bool gaussian,
    int left,
    int top,
    int right,
    int bottom,
  ) {
    final tiles = _paintingLayer.tiles;
    final mask = _inkCoverage;
    final base = _strokeBase;
    final last = _lastSpray;
    final clip =
        hardness < 1 &&
        !gaussian &&
        last != null &&
        last.radius >= radius &&
        last.opacity >= opacity &&
        last.hardness == hardness &&
        last.pigment == pigment;
    final dx = clip ? center.dx - last.center.dx : 0.0;
    final dy = clip ? center.dy - last.center.dy : 0.0;
    final half = (dx * dx + dy * dy) / 2;
    final maxAmount = (opacity * 255).round();
    // A feather fainter than half a coverage level rounds to zero. Clip
    // those rows and columns conservatively before visiting any tiles.
    if (!gaussian && maxAmount == 0) return;
    // Small airbrush dabs have little empty rim to skip. Keep the simple
    // distance calculation there, including the 96 px stress case.
    final wide = radius >= 64;
    final outer = wide && !gaussian && hardness < 1
        ? math.min(
            radius + .5,
            radius * (1 - (1 - hardness) * math.sqrt(.5 / (opacity * 255))) + 1,
          )
        : radius + .5;
    final full = 1 - .5 / radius;
    // A Gaussian already uses squared distance. Other tips only need
    // distance past their hard center or at the antialiased edge.
    final inner = gaussian
        ? full
        : wide
        ? math.min(full, hardness)
        : 0.0;
    final fullSquared = inner * inner - 1e-12;
    const tail = .006737946999085467;
    for (var y = top; y < bottom; y++) {
      final sy = y + .5 - center.dy;
      final remaining = outer * outer - sy * sy;
      if (remaining <= 0) continue;
      final extent = math.sqrt(remaining);
      var x = math.max(left, (center.dx - .5 - extent).ceil());
      var end = math.min(right, (center.dx - .5 + extent).floor() + 1);
      // Beyond the perpendicular bisector the earlier dab was at least
      // as strong and closer. Leave a margin for floating-point ties.
      if (clip) {
        final cut = -half - dy * sy - 1e-6;
        if (dx == 0) {
          if (cut > 0) continue;
        } else {
          final boundary = center.dx - .5 + cut / dx;
          if (dx > 0) {
            x = math.max(x, boundary.floor());
          } else {
            end = math.min(end, boundary.ceil() + 1);
          }
        }
      }
      final v = sy / radius;
      final v2 = v * v;
      while (x < end) {
        final key =
            (y ~/ Sketch.tileSize) * Sketch._stride + x ~/ Sketch.tileSize;
        final stop = math.min(end, x + Sketch.tileSize - x % Sketch.tileSize);
        var index =
            (y % Sketch.tileSize) * Sketch.tileSize + x % Sketch.tileSize;
        var tile = tiles[key];
        final original = base != null && base.containsKey(key)
            ? base[key]
            : tile;
        var painted = mask?[key];
        var changed = false;
        for (; x < stop; x++, index++) {
          final old = tile?[index] ?? 0;
          if (old == pigment) continue;
          final previous = painted?[index] ?? 0;
          if (!gaussian && previous >= maxAmount) continue;
          final u = (x + .5 - center.dx) / radius;
          final squared = u * u + v2;
          if (gaussian && squared >= 1 || u.abs() > 1 || v.abs() > 1) continue;
          var d = 0.0;
          var amount = opacity;
          if (squared >= fullSquared) {
            d = math.sqrt(squared);
            final edge = ((1 - d) * radius + .5).clamp(0.0, 1.0);
            if (edge <= 0) continue;
            amount *= edge;
          }
          int result;
          if (gaussian) {
            amount *= (math.exp(-5 * squared) - tail) / (1 - tail);
            // The fast path requires opaque pigment. Gaussian coverage
            // already includes the edge, so source alpha is the amount.
            result = Sketch._sourceOver(old, pigment, math.min(1.0, amount));
          } else {
            if (hardness < 1 && d > hardness) {
              final feather = ((1 - d) / (1 - hardness)).clamp(0.0, 1.0);
              amount *= feather * feather;
            }
            if (amount >= 1) {
              result = pigment;
            } else {
              final level = (amount * 255).round();
              if (level <= previous) continue;
              painted ??= mask![key] = Uint8List(Sketch.tilePixels);
              painted[index] = level;
              final src = original?[index] ?? 0;
              result =
                  _evenPaint?.over(
                    key,
                    index,
                    original,
                    pigment,
                    level,
                    false,
                  ) ??
                  (src == 0
                      ? (level << 24) | (pigment & 0xffffff)
                      : Sketch.blend(src, pigment, level / 255));
            }
          }
          if (result == old) continue;
          if (!changed) {
            tile = _writableStrokeTile(tiles, key, tile);
            changed = true;
          }
          tile![index] = result;
        }
        if (changed) _touch(key);
      }
    }
    if (!gaussian) {
      _lastSpray = (
        center: center,
        radius: radius,
        opacity: opacity,
        hardness: hardness,
        pigment: pigment,
      );
    }
  }
}
