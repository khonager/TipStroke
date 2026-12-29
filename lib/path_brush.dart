import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui';

import 'vector_art.dart';

enum PathBrushKind { pen, line, rectangle, ellipse, polygon, eraser }

/// A single canvas gesture in document coordinates. Nothing here writes to a
/// document. The owner either discards the gesture or commits its mark once.
final class PathBrush {
  PathBrush({
    required this.kind,
    required this.color,
    required this.width,
    required Offset start,
  }) : _samples = [start] {
    if (!_valid(start) || !width.isFinite || width <= 0 || width > 1e7) {
      _error = 'Invalid SVG brush size or position.';
      return;
    }
    // A tap becomes a circle. Reject unrepresentable coordinates here,
    // before drawing the first live frame, instead of throwing from paint.
    if (kind == PathBrushKind.pen &&
        math.max(start.dx.abs(), start.dy.abs()) + width / 2 > 1e7) {
      _error = 'Invalid SVG dot position.';
      return;
    }
    if (kind == PathBrushKind.pen || kind == PathBrushKind.polygon) {
      final lasso = kind == PathBrushKind.polygon;
      _stroke = VectorMark(
        fill: lasso ? color : null,
        stroke: lasso ? null : color,
        width: width,
        evenOdd: lasso,
      )..moveTo(start.dx, start.dy);
      _trace = Path()
        ..fillType = lasso ? PathFillType.evenOdd : PathFillType.nonZero
        ..moveTo(start.dx, start.dy);
    }
  }

  final PathBrushKind kind;
  final Color color;
  final double width;
  final List<Offset> _samples;
  late final List<Offset> points = UnmodifiableListView(_samples);
  VectorMark? _stroke, _shape;
  Path? _trace;
  String? _error;

  static bool _valid(Offset p) => p.isFinite && p.distanceSquared <= 1e14;

  void add(Offset point) {
    if (_error != null || point == _samples.last) return;
    if (!_valid(point)) {
      _error = 'Invalid SVG point.';
      return;
    }
    final stroke = _stroke;
    if (stroke == null) {
      if (kind != PathBrushKind.eraser && _samples.length > 1) {
        _samples.last = point;
      } else {
        _samples.add(point);
      }
      _shape = null;
      return;
    }

    // Append just the new segment. Preview sends a retained path to Canvas
    // without converting the previous samples into commands again.
    final end = _samples.last;
    try {
      if (kind == PathBrushKind.pen && _samples.length >= 2) {
        final incoming = end - _samples[_samples.length - 2];
        final outgoing = point - end;
        final dot = incoming.dx * outgoing.dx + incoming.dy * outgoing.dy;
        final cross = incoming.dx * outgoing.dy - incoming.dy * outgoing.dx;
        // Carry the tangent through a gentle turn. Shorten it at a sudden
        // slowdown and break at right angles or reversals to avoid loops.
        if (dot > 0 && cross != 0) {
          final len = incoming.distance, step = outgoing.distance;
          final weight = math.min(1.0, step / len) * dot / (3 * len * step);
          final a = end + incoming * weight, b = point - outgoing / 3;
          stroke.cubicTo(a.dx, a.dy, b.dx, b.dy, point.dx, point.dy);
          _trace!.cubicTo(a.dx, a.dy, b.dx, b.dy, point.dx, point.dy);
          _samples.add(point);
          return;
        }
      }
      stroke.lineTo(point.dx, point.dy);
      _trace!.lineTo(point.dx, point.dy);
      _samples.add(point);
    } on FormatException {
      // VectorMark enforces the format's point limit. Never commit a truncated
      // prefix or throw from a pointer callback during a long gesture.
      _error = 'This SVG path is too complex. Try shorter strokes.';
    }
  }

  VectorMark _oval(Rect r, {bool dot = false}) {
    final x = r.center.dx, y = r.center.dy;
    // Four cubic arcs through the extrema, with matching end tangents.
    final a = r.width * .2761423749153967, b = r.height * .2761423749153967;
    return VectorMark(
        stroke: dot ? null : color,
        fill: dot ? color : null,
        width: dot ? 0 : width,
      )
      ..moveTo(x, r.top)
      ..cubicTo(x + a, r.top, r.right, y - b, r.right, y)
      ..cubicTo(r.right, y + b, x + a, r.bottom, x, r.bottom)
      ..cubicTo(x - a, r.bottom, r.left, y + b, r.left, y)
      ..cubicTo(r.left, y - b, x - a, r.top, x, r.top)
      ..close();
  }

  VectorMark? _geometry() {
    final start = _samples.first, end = _samples.last;
    switch (kind) {
      case PathBrushKind.eraser:
        return null;
      case PathBrushKind.pen:
        if (_samples.length > 1) return _stroke;
        return _shape ??= _oval(
          Rect.fromCircle(center: start, radius: width / 2),
          dot: true,
        );
      case PathBrushKind.line:
        if (start == end) return null;
        return _shape ??= (VectorMark(stroke: color, width: width)
          ..moveTo(start.dx, start.dy)
          ..lineTo(end.dx, end.dy));
      case PathBrushKind.rectangle:
      case PathBrushKind.ellipse:
        final r = Rect.fromPoints(start, end);
        if (r.isEmpty) return null;
        if (kind == PathBrushKind.ellipse) return _shape ??= _oval(r);
        return _shape ??= (VectorMark(stroke: color, width: width)
          ..moveTo(r.left, r.top)
          ..lineTo(r.right, r.top)
          ..lineTo(r.right, r.bottom)
          ..lineTo(r.left, r.bottom)
          ..close());
      case PathBrushKind.polygon:
        return _samples.length < 3 ? null : _stroke;
    }
  }

  void paint(Canvas canvas) {
    if (_error != null) return;
    if (kind == PathBrushKind.eraser) {
      canvas.drawCircle(
        _samples.last,
        width / 2,
        Paint()..color = const Color(0x50000000),
      );
      canvas.drawCircle(
        _samples.last,
        width / 2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0
          ..color = const Color(0xffffffff),
      );
      return;
    }
    if (_stroke != null && _samples.length > 1) {
      final ink = Paint()..color = color;
      if (kind == PathBrushKind.pen) {
        ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
      }
      canvas.drawPath(_trace!, ink);
      return;
    }
    _geometry()?.paint(canvas);
  }

  /// The result belongs to the caller. A lasso uses the same even-odd rule as
  /// ordinary selections, including when the outline crosses itself.
  VectorMark? finish() {
    if (_error case final message?) throw FormatException(message);
    final mark = _geometry()?.copy();
    if (mark != null && kind == PathBrushKind.polygon) {
      final edge = points[1] - points.first;
      if (!points.skip(2).any((p) {
        final v = p - points.first;
        return edge.dx * v.dy != edge.dy * v.dx;
      }))
        return null;
      mark.close();
    }
    return mark;
  }
}
