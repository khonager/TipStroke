import 'dart:math' as math;
import 'dart:ui';

class PixelSelection {
  PixelSelection.rectangle(this.bounds) : vertices = null;
  PixelSelection._(this.bounds, this.vertices);
  final Rect bounds;
  final List<Offset>? vertices;
  final _rows = <int, List<double>>{};

  static PixelSelection? polygon(List<Offset> points, Rect canvas) {
    if (points.length < 3) return null;
    var area = 0.0;
    for (int i = 0; i < points.length; i++) {
      final a = points[i], b = points[(i + 1) % points.length];
      area += a.dx * b.dy - b.dx * a.dy;
    }
    // Self-intersecting contours can still contain pixels, so check bounds separately.
    final bounds = extent(points).intersect(canvas);
    if (bounds.isEmpty || (points.length == 3 && area.abs() < .01)) return null;
    return PixelSelection._(
      Rect.fromLTRB(
        bounds.left.floorToDouble(),
        bounds.top.floorToDouble(),
        bounds.right.ceilToDouble(),
        bounds.bottom.ceilToDouble(),
      ),
      List.unmodifiable(points),
    );
  }

  static Rect extent(List<Offset> points) {
    var x = points.first.dx, y = points.first.dy, r = x, b = y;
    for (final p in points.skip(1)) {
      x = math.min(x, p.dx);
      y = math.min(y, p.dy);
      r = math.max(r, p.dx);
      b = math.max(b, p.dy);
    }
    return Rect.fromLTRB(x, y, r, b);
  }

  List<Offset> get outline =>
      vertices ??
      [bounds.topLeft, bounds.topRight, bounds.bottomRight, bounds.bottomLeft];
  Path get path => Path()
    ..fillType = PathFillType.evenOdd
    ..addPolygon(outline, true);

  bool contains(int x, int y) {
    if (x < bounds.left ||
        x >= bounds.right ||
        y < bounds.top ||
        y >= bounds.bottom)
      return false;
    final points = vertices;
    if (points == null) return true;
    final edges = _rows.putIfAbsent(y, () {
      final crossings = <double>[], at = y + .5;
      for (int i = 0; i < points.length; i++) {
        final a = points[i], b = points[(i + 1) % points.length];
        if ((a.dy > at) != (b.dy > at))
          crossings.add(a.dx + (at - a.dy) * (b.dx - a.dx) / (b.dy - a.dy));
      }
      return crossings..sort();
    });
    final at = x + .5;
    for (int i = 0; i + 1 < edges.length; i += 2) {
      if (at < edges[i]) break;
      if (at < edges[i + 1]) return true;
    }
    return false;
  }
}

class PixelTransform {
  PixelTransform({
    required this.center,
    this.offset = Offset.zero,
    this.scale = 1,
    this.turns = 0,
    this.flipX = false,
    this.flipY = false,
  }) : cs = math.cos(turns * math.pi / 4),
       sn = math.sin(turns * math.pi / 4);
  final Offset center, offset;
  final double scale, cs, sn;
  final int turns; // Eighth turns, matching the editor's 45-degree step.
  final bool flipX, flipY;
  bool get translationOnly => turns % 8 == 0 && scale == 1 && !flipX && !flipY;
  Offset forward(Offset p) {
    final x = (p.dx - center.dx) * scale * (flipX ? -1 : 1),
        y = (p.dy - center.dy) * scale * (flipY ? -1 : 1);
    return center + offset + Offset(x * cs - y * sn, x * sn + y * cs);
  }

  Offset inverse(Offset p) {
    final d = p - center - offset;
    return center +
        Offset(
          (d.dx * cs + d.dy * sn) / scale * (flipX ? -1 : 1),
          (d.dy * cs - d.dx * sn) / scale * (flipY ? -1 : 1),
        );
  }
}
