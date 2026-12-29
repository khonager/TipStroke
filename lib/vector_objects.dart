import 'dart:math' as math;
import 'dart:ui';

import 'selection_geometry.dart';
import 'vector_art.dart';
import 'vector_source.dart';

/// A selection in the common canvas chooses whole SVG objects. The indices
/// belong to this immutable source and follow its back-to-front paint order.
Set<int> selectedPaths(VectorSource source, PixelSelection? selection) {
  final objects = _objects(source);
  if (selection == null) return objects._marks.asMap().keys.toSet();
  final result = <int>{};
  if (selection.bounds.isEmpty) return result;
  final mask = selection.path;
  for (final (i, mark) in objects._marks.indexed) {
    final bounds = objects._bounds[i];
    if (bounds == null || !selection.bounds.overlaps(bounds)) continue;
    if (_filled(mark) && _overlaps(mask, objects._geometry(i))) {
      result.add(i);
    } else if (_stroked(mark)) {
      final r = mark.width / 2;
      if (_touchesStroke(
        mark,
        selection.bounds,
        r,
        (a, b) =>
            mask.contains(a) ||
            mask.contains(b) ||
            _overlaps(mask, _capsule(a, b, r)),
      )) {
        result.add(i);
      }
    }
  }
  return result;
}

Rect? pathBounds(VectorSource source, Set<int> indices) {
  final objects = _objects(source);
  Rect? result;
  for (final i in indices) {
    final box = objects._bounds[i];
    if (box != null) result = result?.expandToInclude(box) ?? box;
  }
  return result;
}

VectorSource transformPaths(
  VectorSource source,
  Set<int> indices,
  PixelTransform pose,
) {
  if (!pose.valid || pose.mesh != null || pose.scaleX != pose.scaleY) {
    throw ArgumentError('SVG stroke widths require uniform scaling.');
  }
  if (indices.isEmpty || pose.translationOnly && pose.offset == Offset.zero) {
    return source;
  }
  final frame = source.frame();
  for (final i in indices) {
    final mark = frame.marks[i];
    for (var p = 0; p < mark.points.length; p++) {
      mark.points[p] = pose.forward(mark.points[p]);
    }
    mark.width *= pose.scale * pose.scaleX;
  }
  return VectorSource.fromFrame(frame);
}

VectorSource? copyPaths(VectorSource source, Set<int> indices) =>
    _subset(source, indices, copy: true);

/// Null means the operation removed all visible geometry. The document
/// decides how to represent this in history (e.g. an empty path layer).
VectorSource? removePaths(VectorSource source, Set<int> indices) =>
    _subset(source, indices, copy: false);

VectorSource? _subset(
  VectorSource source,
  Set<int> indices, {
  required bool copy,
}) {
  final objects = _objects(source);
  final keep = <VectorMark>[];
  var painted = false;
  for (final (i, mark) in objects._marks.indexed) {
    if (indices.contains(i) != copy) continue;
    keep.add(mark);
    painted |= objects._bounds[i] != null;
  }
  if (!painted) return null;
  if (keep.length == objects._marks.length) return source;
  return VectorSource.fromFrame(VectorFrame(source.size, keep));
}

int? hitPath(VectorSource source, Offset point, {double tolerance = 0}) =>
    _objects(source).hit(point, tolerance: tolerance);

/// One hit test for a complete object-eraser gesture. Each adjacent pair
/// sweeps a disc, so a rapid stroke cannot step over a thin path between
/// events. A mark is returned at most once, even on a backtracking gesture.
Set<int> sweptPaths(VectorSource source, List<Offset> trail, double radius) {
  if (!radius.isFinite ||
      radius <= 0 ||
      trail.isEmpty ||
      trail.any((p) => !p.isFinite))
    return {};
  final objects = _objects(source);
  final hit = <int>{};
  final candidates = <int>[
    for (final (i, box) in objects._bounds.indexed)
      if (box != null) i,
  ];
  final extent = PixelSelection.extent(trail).inflate(radius);
  candidates.removeWhere((i) => !objects._bounds[i]!.overlaps(extent));
  for (
    var k = trail.length == 1 ? 0 : 1;
    k < trail.length && candidates.isNotEmpty;
    k++
  ) {
    final a = trail[k == 0 ? 0 : k - 1], b = trail[k];
    final area = Rect.fromPoints(a, b), query = area.inflate(radius);
    Path? capsule;
    candidates.removeWhere((i) {
      if (!objects._bounds[i]!.overlaps(query)) return false;
      final m = objects._marks[i];
      if (_filled(m)) {
        final fill = objects._geometry(i);
        if (fill.contains(a) ||
            fill.contains(b) ||
            _overlaps(fill, capsule ??= _capsule(a, b, radius)))
          return hit.add(i);
      }
      if (!_stroked(m)) return false;
      final distance = radius + m.width / 2;
      if (!_touchesStroke(
        m,
        area,
        distance,
        (c, d) => _segmentsNear(a, b, c, d, distance * distance),
      ))
        return false;
      return hit.add(i);
    });
  }
  return hit;
}

// Disjoint segments have a closest pair containing at least one endpoint.
// Interior intersections also count even when all four endpoints are distant.
bool _segmentsNear(Offset a, Offset b, Offset c, Offset d, double threshold2) {
  double cross(Offset v, Offset w) => v.dx * w.dy - v.dy * w.dx;
  final ab = b - a, cd = d - c;
  return cross(ab, c - a) * cross(ab, d - a) < 0 &&
          cross(cd, a - c) * cross(cd, b - c) < 0 ||
      _distance2(a, c, d) <= threshold2 ||
      _distance2(b, c, d) <= threshold2 ||
      _distance2(c, a, b) <= threshold2 ||
      _distance2(d, a, b) <= threshold2;
}

// One weakly keyed hit index. Never retain a Path per layer per undo step or
// rebuild a defensive copy of every mark at the incoming pointer frequency.
var _last = Expando<VectorHitTester>();

VectorHitTester _objects(VectorSource source) {
  final old = _last[source];
  if (old != null) return old;
  _last = Expando<VectorHitTester>();
  return _last[source] = VectorHitTester(source);
}

class VectorHitTester {
  VectorHitTester(VectorSource source) : _marks = source.frame().marks;

  final List<VectorMark> _marks;
  late final _bounds = _marks.map(_paintBounds).toList(growable: false);
  final _paths = <int, Path>{};
  Path _geometry(int i) => _paths[i] ??= _marks[i].path;

  /// Test the painted part, preserving fill-rule holes and genuinely empty
  /// areas inside an outline. Tolerance is additional slop in document units.
  int? hit(Offset point, {double tolerance = 0}) {
    if (!point.isFinite || !tolerance.isFinite || tolerance < 0) return null;
    for (var i = _marks.length - 1; i >= 0; i--) {
      final box = _bounds[i];
      if (box == null ||
          point.dx < box.left - tolerance ||
          point.dx > box.right + tolerance ||
          point.dy < box.top - tolerance ||
          point.dy > box.bottom + tolerance)
        continue;
      final mark = _marks[i];
      if (_filled(mark)) {
        final fill = _geometry(i);
        if (fill.contains(point) ||
            tolerance > 0 &&
                _overlaps(
                  fill,
                  Path()..addOval(
                    Rect.fromCircle(center: point, radius: tolerance),
                  ),
                )) {
          return i;
        }
      }
      if (!_stroked(mark)) continue;
      final r = tolerance + mark.width / 2;
      if (_touchesStroke(
        mark,
        Rect.fromPoints(point, point),
        r,
        (a, b) => _distance2(point, a, b) <= r * r,
      ))
        return i;
    }
    return null;
  }
}

bool _filled(VectorMark m) => (m.fill?.a ?? 0) > 0;
bool _stroked(VectorMark m) => (m.stroke?.a ?? 0) > 0 && m.width > 0;

Rect? _paintBounds(VectorMark m) {
  if (!_filled(m) && !_stroked(m)) return null;
  final bounds = PixelSelection.extent(m.points)
      .inflate(_stroked(m) ? m.width / 2 : 0);
  return bounds.isEmpty ? null : bounds;
}

bool _overlaps(Path a, Path b) =>
    !Path.combine(PathOperation.intersect, a, b).getBounds().isEmpty;

// Each line segment with its round caps covers the matching stroke, including
// the outside of joins. The mask can include holes and disconnected islands.
Path _capsule(Offset a, Offset b, double radius) {
  final d = b - a;
  final start = Rect.fromCircle(center: a, radius: radius);
  if (d == Offset.zero) return Path()..addOval(start);
  final end = Rect.fromCircle(center: b, radius: radius);
  final angle = d.direction + math.pi / 2;
  return Path()
    ..arcTo(start, angle, math.pi, true)
    ..arcTo(end, angle - math.pi, math.pi, false)
    ..close();
}

double _distance2(Offset p, Offset a, Offset b) {
  final d = b - a, v = p - a;
  final length2 = d.distanceSquared;
  if (length2 == 0) return v.distanceSquared;
  final projection = ((v.dx * d.dx + v.dy * d.dy) / length2).clamp(0.0, 1.0);
  return (v - d * projection).distanceSquared;
}

bool _touchesStroke(
  VectorMark mark,
  Rect area,
  double radius,
  bool Function(Offset, Offset) intersects,
) {
  final query = area.inflate(radius);
  bool close(Offset a, Offset b) =>
      !(math.max(a.dx, b.dx) < query.left ||
          math.min(a.dx, b.dx) > query.right ||
          math.max(a.dy, b.dy) < query.top ||
          math.min(a.dy, b.dy) > query.bottom);

  // Reject distant cubic hulls before subdividing. This keeps long, thin
  // lines selectable even when their endpoints are far outside the canvas.
  // Only hit testing approximates curves. Edits retain all original handles.
  final precision = (radius / 32).clamp(1 / 65536, 1 / 64);
  bool cubic(Offset a, Offset b, Offset c, Offset d, int depth) {
    final hull = Rect.fromPoints(a, d).expandToInclude(Rect.fromPoints(b, c));
    if (hull.left > query.right ||
        hull.right < query.left ||
        hull.top > query.bottom ||
        hull.bottom < query.top)
      return false;
    if (depth == 24 ||
        (_distance2(b, a, d) <= precision * precision &&
            _distance2(c, a, d) <= precision * precision)) {
      return intersects(a, d);
    }
    final ab = (a + b) / 2, bc = (b + c) / 2, cd = (c + d) / 2;
    final left = (ab + bc) / 2, right = (bc + cd) / 2;
    final mid = (left + right) / 2;
    return cubic(a, ab, left, mid, depth + 1) ||
        cubic(mid, right, cd, d, depth + 1);
  }

  var p = Offset.zero, start = Offset.zero;
  var k = 0;
  for (final op in mark.commands) {
    switch (op) {
      case 'M':
        p = start = mark.points[k++];
      case 'L':
      case 'Z':
        final next = op == 'L' ? mark.points[k++] : start;
        if (close(p, next) && intersects(p, next)) return true;
        p = next;
      case 'C':
        final b = mark.points[k++], c = mark.points[k++], d = mark.points[k++];
        if (cubic(p, b, c, d, 0)) return true;
        p = d;
    }
  }
  return false;
}
