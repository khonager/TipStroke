import 'dart:math' as math;
import 'dart:ui';

enum ShapeKind {
  line,
  circle,
  ellipse,
  rectangle,
  square,
  triangle,
  arrow,
  curve,
}

/// Geometry shared by both Flutter hosts. Recognition thresholds and outline
/// sampling match core/geometry/QuickShape.kt and ElasticLine.kt.
class QuickShape {
  const QuickShape(this.kind, this.points);

  final ShapeKind kind;
  final List<Offset> points;
  bool get closed => switch (kind) {
    ShapeKind.circle ||
    ShapeKind.ellipse ||
    ShapeKind.rectangle ||
    ShapeKind.square ||
    ShapeKind.triangle => true,
    _ => false,
  };

  static Rect bounds(List<Offset> points) {
    var left = points.first.dx,
        right = left,
        top = points.first.dy,
        bottom = top;
    for (final p in points) {
      left = math.min(left, p.dx);
      right = math.max(right, p.dx);
      top = math.min(top, p.dy);
      bottom = math.max(bottom, p.dy);
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  /// Always adjust the original fit, so moving back to the grab restores it.
  QuickShape adjusted(Offset grab, Offset pointer) {
    final delta = pointer - grab;
    if (delta == Offset.zero) return this;
    if (kind == ShapeKind.curve) {
      return QuickShape(kind, [
        for (var i = 0; i < points.length; i++)
          points[i] +
              delta *
                  (4 *
                      i *
                      (points.length - 1 - i) /
                      math.pow(points.length - 1, 2)),
      ]);
    }
    final anchor = closed ? bounds(points).center : points.first;
    var handle = closed ? grab : points.last;
    if (kind == ShapeKind.arrow) {
      for (final p in points) {
        if ((p - anchor).distanceSquared > (handle - anchor).distanceSquared)
          handle = p;
      }
    }
    final from = handle - anchor, to = from + delta, radius = from.distance;
    if (radius < .001) return this;
    final scale = (to.distance / radius).clamp(.02, 100);
    final angle = to.distance < .001 ? 0.0 : to.direction - from.direction;
    final x = math.cos(angle) * scale, y = math.sin(angle) * scale;
    return QuickShape(kind, [
      for (final p in points)
        anchor +
            Offset(
              (p.dx - anchor.dx) * x - (p.dy - anchor.dy) * y,
              (p.dx - anchor.dx) * y + (p.dy - anchor.dy) * x,
            ),
    ]);
  }

  QuickShape withArrowhead() {
    if (kind != ShapeKind.line) return this;
    final a = points.first, b = points.last, v = b - a;
    final wing = Offset(-v.dy, v.dx) * .13;
    return QuickShape(
      ShapeKind.arrow,
      _densify([a, b, b - v * .22 + wing, b, b - v * .22 - wing]),
    );
  }

  static double _cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;
  static double _dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;
  static double _segmentDistance(Offset p, Offset a, Offset b) {
    final v = b - a,
        t = (_dot(p - a, v) / math.max(.00001, v.distanceSquared)).clamp(
          0.0,
          1.0,
        );
    return (p - a - v * t).distance;
  }

  static List<Offset> _densify(List<Offset> vertices) {
    final outline = <Offset>[];
    for (var i = 1; i < vertices.length; i++) {
      final a = vertices[i - 1], v = vertices[i] - a;
      final n = (v.distance / 2).ceil().clamp(1, 128);
      for (var j = 0; j < n; j++) {
        outline.add(a + v * (j / n));
      }
    }
    return outline..add(vertices.last);
  }

  static List<Offset> _simplify(List<Offset> p, double tolerance) {
    if (p.length <= 2) return p;
    var index = 0, farthest = tolerance;
    for (var i = 1; i < p.length - 1; i++) {
      final distance = _segmentDistance(p[i], p.first, p.last);
      if (distance > farthest) {
        index = i;
        farthest = distance;
      }
    }
    if (index == 0) return [p.first, p.last];
    return (_simplify(p.sublist(0, index + 1), tolerance)..removeLast()) +
        _simplify(p.sublist(index), tolerance);
  }

  static QuickShape? recognize(List<Offset> input) {
    if (input.length < 3) return null;
    final p = input.length <= 512
        ? input
        : List.generate(512, (i) => input[i * (input.length - 1) ~/ 511]);
    final box = bounds(p),
        diagonal = box.size.bottomRight(Offset.zero).distance;
    if (!diagonal.isFinite || diagonal < 1) return null;
    var length = 0.0;
    for (var i = 1; i < p.length; i++) {
      length += (p[i] - p[i - 1]).distance;
    }
    final gap = (p.last - p.first).distance, tolerance = diagonal * .055;
    if (gap >= diagonal * .22 || length <= diagonal * 2) {
      if (gap > diagonal * .8 &&
          length < gap * 1.18 &&
          p.every(
            (v) => _segmentDistance(v, p.first, p.last) < diagonal * .07,
          )) {
        return QuickShape(ShapeKind.line, _densify([p.first, p.last]));
      }
      final c = _simplify(p, tolerance);
      if (c.length != 5) return null;
      final shaft = (c[1] - c[0]).distance;
      if (shaft <= diagonal * .65 || (c[3] - c[1]).distance >= shaft * .15)
        return null;
      final unit = (c[1] - c[0]) / shaft, normal = Offset(-unit.dy, unit.dx);
      final a = c[2] - c[1], b = c[4] - c[1];
      final sideA = _dot(a, normal), sideB = _dot(b, normal);
      final depth = -_dot(a + b, unit) / 2,
          width = (sideA.abs() + sideB.abs()) / 2;
      if (depth < shaft * .1 ||
          depth > shaft * .55 ||
          width < shaft * .06 ||
          width > shaft * .4 ||
          sideA * sideB >= 0)
        return null;
      final center = c[1] - unit * depth, wing = normal * (width * sideA.sign);
      return QuickShape(
        ShapeKind.arrow,
        _densify([c[0], c[1], center + wing, c[1], center - wing]),
      );
    }
    final loop = [...p.take(p.length - 1), p.first];
    var split = 0;
    for (var i = 1; i < loop.length; i++) {
      if ((loop[i] - p.first).distanceSquared >
          (loop[split] - p.first).distanceSquared)
        split = i;
    }
    final corners =
        (_simplify(loop.sublist(0, split + 1), tolerance)..removeLast()) +
        (_simplify(loop.sublist(split), tolerance)..removeLast());
    if (corners.length > 3 &&
        _segmentDistance(corners.first, corners.last, corners[1]) < tolerance) {
      corners.removeAt(0);
    }
    if (corners.length == 3 &&
        _cross(corners[1] - corners[0], corners[2] - corners[0]).abs() >
            diagonal * diagonal * .15) {
      return QuickShape(
        ShapeKind.triangle,
        _densify([...corners, corners.first]),
      );
    }
    if (corners.length == 4) {
      final sides = [
        for (var i = 0; i < 4; i++) corners[(i + 1) % 4] - corners[i],
      ];
      final w = (sides[0].distance + sides[2].distance) / 2,
          h = (sides[1].distance + sides[3].distance) / 2;
      final rightAngles = List.generate(4, (i) {
        final a = sides[i], b = sides[(i + 1) % 4];
        return _dot(a, b).abs() / math.max(.001, a.distance * b.distance) < .3;
      }).every((a) => a);
      if (rightAngles && math.min(w, h) > diagonal * .15) {
        final center = corners.reduce((a, b) => a + b) / 4;
        final unit = sides.first / sides.first.distance;
        final normal =
            Offset(-unit.dy, unit.dx) * _cross(sides[0], sides[1]).sign;
        final square = (w - h).abs() / math.max(w, h) < .15;
        final x = unit * (square ? (w + h) / 4 : w / 2),
            y = normal * (square ? (w + h) / 4 : h / 2);
        return QuickShape(
          square ? ShapeKind.square : ShapeKind.rectangle,
          _densify([
            center - x - y,
            center + x - y,
            center + x + y,
            center - x + y,
            center - x - y,
          ]),
        );
      }
    }
    final rx = box.width / 2, ry = box.height / 2, center = box.center;
    if (math.min(rx, ry) < diagonal * .12) return null;
    var error = 0.0, winding = 0.0;
    for (var i = 0; i < p.length; i++) {
      final v = p[i] - center;
      final e = (Offset(v.dx / rx, v.dy / ry).distance - 1).abs();
      if (e > .25) return null;
      error += e;
      if (i > 0) winding += _cross(p[i - 1] - center, v);
    }
    if (error / p.length > .08 || length > 2 * math.pi * math.max(rx, ry) * 1.3)
      return null;
    final circle = (rx - ry).abs() / math.max(rx, ry) < .2;
    final r = circle ? (rx + ry) / 2 : rx, s = circle ? r : ry;
    final start = math.atan2(
      (p.first.dy - center.dy) / ry,
      (p.first.dx - center.dx) / rx,
    );
    final arc = (winding < 0 ? -1 : 1) * 2 * math.pi / 256;
    final outline = [
      for (var i = 0; i < 256; i++)
        center +
            Offset(
              r * math.cos(start + arc * i),
              s * math.sin(start + arc * i),
            ),
    ];
    return QuickShape(
      circle ? ShapeKind.circle : ShapeKind.ellipse,
      outline..add(outline.first),
    );
  }

  static QuickShape? elastic(List<Offset> p) {
    if (p.length < 2) return null;
    final a = p.first, b = p.last, n = math.min(128, p.length);
    var total = Offset.zero, weight = 0.0;
    for (var i = 0; i < n; i++) {
      final t = i / (n - 1), u = 1 - t, w = 2 * u * t;
      total +=
          (p[i * (p.length - 1) ~/ (n - 1)] - a * (u * u) - b * (t * t)) * w;
      weight += w * w;
    }
    final control = weight > .0001 ? total / weight : (a + b) / 2;
    return QuickShape(
      ShapeKind.curve,
      List.generate(129, (i) {
        final t = i / 128, u = 1 - t;
        return a * (u * u) + control * (2 * u * t) + b * (t * t);
      }),
    );
  }
}
