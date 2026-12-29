import 'dart:math' as math;
import 'dart:ui';

enum SelectionTransformMode {
  uniform,
  freeform,
  distort,
  warp,
  push,
  bulge,
  pinch,
}

/// The same 16-by-16 triangulation used by editable native image layers.
class WarpMesh {
  WarpMesh._(List<Offset> vertices) : points = List.unmodifiable(vertices);
  factory WarpMesh.fromCoordinates(List<double> coordinates) {
    if (coordinates.length != side * side * 2 ||
        coordinates.any((v) => !v.isFinite)) {
      throw const FormatException('Invalid photo warp mesh.');
    }
    return WarpMesh._([
      for (var i = 0; i < coordinates.length; i += 2)
        Offset(coordinates[i], coordinates[i + 1]),
    ]);
  }
  factory WarpMesh.identity() => _identity;
  static const cells = 16, side = cells + 1;
  static final _identity = WarpMesh._(List.generate(side * side, _uv));
  static Offset _uv(int i) => Offset((i % side) / cells, (i ~/ side) / cells);
  static final List<int> indices = List.unmodifiable([
    for (int row = 0; row < cells; row++)
      for (int col = 0; col < cells; col++) ..._cellIndices(row * side + col),
  ]);
  static List<int> _cellIndices(int i) => [
    i,
    i + 1,
    i + side,
    i + side + 1,
    i + side,
    i + 1,
  ];
  final List<Offset> points;

  Offset map(Offset uv) {
    final x = uv.dx.clamp(0.0, 1.0) * cells, y = uv.dy.clamp(0.0, 1.0) * cells;
    final col = math.min(cells - 1, x.floor()),
        row = math.min(cells - 1, y.floor());
    final a = x - col, b = y - row, i = row * side + col;
    if (a + b <= 1)
      return points[i] +
          (points[i + 1] - points[i]) * a +
          (points[i + side] - points[i]) * b;
    final end = points[i + side + 1];
    return end +
        (points[i + side] - end) * (1 - a) +
        (points[i + 1] - end) * (1 - b);
  }

  static double _cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;
  Rect get bounds => _bounds;
  late final Rect _bounds = Rect.fromLTRB(
    points.map((p) => p.dx).reduce(math.min),
    points.map((p) => p.dy).reduce(math.min),
    points.map((p) => p.dx).reduce(math.max),
    points.map((p) => p.dy).reduce(math.max),
  );
  int _column(double x) =>
      ((x - _bounds.left) * cells / _bounds.width).floor().clamp(0, cells - 1);
  int _row(double y) =>
      ((y - _bounds.top) * cells / _bounds.height).floor().clamp(0, cells - 1);

  // Index deformed triangles once so rasterization doesn't scan 512 faces per pixel.
  late final List<List<int>> _bins = _index();
  List<List<int>> _index() {
    final bins = List.generate(cells * cells, (_) => <int>[]);
    for (var n = 0; n < indices.length; n += 3) {
      final a = points[indices[n]],
          b = points[indices[n + 1]],
          c = points[indices[n + 2]];
      final left = _column(math.min(a.dx, math.min(b.dx, c.dx))),
          right = _column(math.max(a.dx, math.max(b.dx, c.dx)));
      final top = _row(math.min(a.dy, math.min(b.dy, c.dy))),
          bottom = _row(math.max(a.dy, math.max(b.dy, c.dy)));
      for (var y = top; y <= bottom; y++) {
        for (var x = left; x <= right; x++) {
          bins[y * cells + x].add(n);
        }
      }
    }
    return bins;
  }

  Offset? inverse(Offset p) {
    if (_bounds.isEmpty ||
        !p.dx.isFinite ||
        !p.dy.isFinite ||
        p.dx < _bounds.left ||
        p.dx > _bounds.right ||
        p.dy < _bounds.top ||
        p.dy > _bounds.bottom)
      return null;
    for (final n in _bins[_row(p.dy) * cells + _column(p.dx)]) {
      final ia = indices[n], ib = indices[n + 1], ic = indices[n + 2];
      final a = points[ia], b = points[ib] - a, c = points[ic] - a, d = p - a;
      final det = _cross(b, c);
      if (det.abs() < 1e-10) continue;
      final u = _cross(d, c) / det, v = _cross(b, d) / det;
      if (u < -1e-8 || v < -1e-8 || u + v > 1 + 1e-8) continue;
      final origin = _uv(ia);
      return origin + (_uv(ib) - origin) * u + (_uv(ic) - origin) * v;
    }
    return null;
  }

  /// Conservative original-space rectangles for tiles intersecting a warped unit-space area.
  /// Inverting only its four corners would miss triangles along a curved edge.
  Iterable<Rect> sourceBoundsFor(Rect target) sync* {
    final hit = target.intersect(_bounds);
    if (hit.isEmpty) return;
    final faces = <int>{};
    for (var row = _row(hit.top); row <= _row(hit.bottom); row++) {
      for (var col = _column(hit.left); col <= _column(hit.right); col++) {
        faces.addAll(_bins[row * cells + col]);
      }
    }
    for (final n in faces) {
      final ia = indices[n], ib = indices[n + 1], ic = indices[n + 2];
      final a = points[ia], b = points[ib] - a, c = points[ic] - a;
      final det = _cross(b, c);
      if (det.abs() < 1e-10) continue;
      final origin = _uv(ia), ub = _uv(ib) - origin, uc = _uv(ic) - origin;
      Offset project(Offset p) {
        final d = p - a;
        return origin + ub * (_cross(d, c) / det) + uc * (_cross(b, d) / det);
      }

      final box =
          Rect.fromPoints(
            project(hit.topLeft),
            project(hit.bottomRight),
          ).expandToInclude(
            Rect.fromPoints(project(hit.topRight), project(hit.bottomLeft)),
          );
      final triangle = Rect.fromPoints(
        _uv(ib),
        _uv(ic),
      ).expandToInclude(Rect.fromPoints(origin, origin));
      final result = box.intersect(triangle);
      if (!result.isEmpty) yield result;
    }
  }

  WarpMesh _edit(Offset Function(int, Offset) transform) {
    final result = List.generate(points.length, (i) => transform(i, points[i]));
    for (var i = 0; i < indices.length; i += 3) {
      final a = result[indices[i]],
          b = result[indices[i + 1]],
          c = result[indices[i + 2]];
      if (!a.dx.isFinite ||
          !a.dy.isFinite ||
          !b.dx.isFinite ||
          !b.dy.isFinite ||
          !c.dx.isFinite ||
          !c.dy.isFinite ||
          _cross(b - a, c - a) <= 1e-7)
        return this;
    }
    return WarpMesh._(result);
  }

  WarpMesh moveControl(int column, int row, int divisions, Offset delta) {
    if (![1, 2, 4, 8].contains(divisions) ||
        column < 0 ||
        column > divisions ||
        row < 0 ||
        row > divisions)
      return this;
    return _edit((i, p) {
      final uv = _uv(i) * divisions.toDouble();
      final weight =
          math.max(0.0, 1 - (uv.dx - column).abs()) *
          math.max(0.0, 1 - (uv.dy - row).abs());
      return p + delta * weight;
    });
  }

  WarpMesh deform(
    SelectionTransformMode tool,
    Offset center,
    Offset delta,
    double radius,
    double aspect,
  ) {
    if (radius <= 0 || aspect <= 0) return this;
    final magnitude = math.min(
      .1,
      Offset(delta.dx * aspect, delta.dy).distance,
    );
    return _edit((_, p) {
      final d = p - center;
      final distanceSquared =
          Offset(d.dx * aspect, d.dy).distanceSquared / (radius * radius);
      final falloff = math.max(0.0, 1 - distanceSquared),
          weight = falloff * falloff;
      return switch (tool) {
        SelectionTransformMode.push => p + delta * weight,
        SelectionTransformMode.bulge => p + d * (magnitude * 4 * weight),
        SelectionTransformMode.pinch => p - d * (magnitude * 4 * weight),
        _ => p,
      };
    });
  }

  WarpMesh distortCorner(int column, int row, Offset delta) {
    if (column < 0 || column > 1 || row < 0 || row > 1) return this;
    final corners = [
      points[0],
      points[cells],
      points.last,
      points[cells * side],
    ];
    final moved = List.of(corners), i = row == 0 ? column : 3 - column;
    moved[i] += delta;
    final before = _Projection.from(corners), after = _Projection.from(moved);
    if (before == null || after == null) return this;
    return _edit((i, p) {
      final uv = _uv(i);
      return p + after.map(uv) - before.map(uv);
    });
  }
}

class _Projection {
  _Projection(this.a, this.b, this.d, this.g, this.h);
  final Offset a, b, d;
  final double g, h;
  static _Projection? from(List<Offset> quad) {
    final a = quad[0], b = quad[1], c = quad[2], d = quad[3];
    final e = b - c, f = d - c, s = a - b + c - d;
    final det = WarpMesh._cross(e, f);
    if (det.abs() < 1e-8) return null;
    final g = WarpMesh._cross(s, f) / det, h = WarpMesh._cross(e, s) / det;
    if (1 + g <= 1e-6 || 1 + h <= 1e-6 || 1 + g + h <= 1e-6) return null;
    return _Projection(a, b - a + b * g, d - a + d * h, g, h);
  }

  Offset map(Offset uv) =>
      (a + b * uv.dx + d * uv.dy) / (1 + g * uv.dx + h * uv.dy);
}
