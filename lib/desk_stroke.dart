import 'dart:ui';

import 'sketch.dart';

/// Temporary travel guide in document coordinates. Keep it independent of the
/// tile cache, undo, recording and the amount of empty space around the page.
class DeskStroke {
  static const _limit = 512;
  final _chunks = <Path>[];
  int _segments = 0;
  Offset? _last;
  double _diameter = 0;
  bool _connected = false;

  void clear() {
    _chunks.clear();
    _segments = 0;
    _last = null;
    _connected = false;
  }

  void begin(Sketch doc, Offset at, double scale) {
    clear();
    _diameter = doc.diameterAtScale(scale);
    _last = at;
  }

  bool get started => _last != null;

  // A fast event can traverse the whole page between two exterior points.
  bool crosses(Rect paper, Offset at) {
    final from = _last!;
    final delta = at - from;
    var low = 0.0, high = 1.0;
    bool overlaps(double origin, double step, double end) {
      if (step == 0) return origin >= 0 && origin < end;
      final enter = ((step > 0 ? 0 : end) - origin) / step;
      final exit = ((step > 0 ? end : 0) - origin) / step;
      if (enter > low) low = enter;
      if (exit < high) high = exit;
      return low < high;
    }

    return paper.contains(at) ||
        (overlaps(from.dx, delta.dx, paper.width) &&
            overlaps(from.dy, delta.dy, paper.height));
  }

  void replace(Sketch doc, List<RevealPoint> samples, double scale) {
    if (!started || samples.isEmpty) return;
    begin(doc, samples.first.point, scale);
    for (final sample in samples.skip(1)) {
      extend(doc, sample.point);
    }
  }

  void extend(Sketch doc, Offset at) {
    final from = _last;
    if (from == null || !at.isFinite) return;
    if (doc.activePixelTip == PixelTip.line) {
      clear();
      _last = from;
    } else {
      _last = at;
    }
    final r = _diameter / 2;
    bool inside(Offset p) =>
        p.dx >= r &&
        p.dy >= r &&
        p.dx <= doc.width - r &&
        p.dy <= doc.height - r;
    if (inside(from) && inside(at)) {
      _connected = false;
      return;
    }
    if (_segments++ % _limit == 0) {
      if (_chunks.length == 4) _chunks.removeAt(0);
      _chunks.add(Path());
      _connected = false;
    }
    final path = _chunks.last;
    if (!_connected) path.moveTo(from.dx, from.dy);
    path.lineTo(at.dx, at.dy);
    _connected = true;
  }

  void paint(Canvas canvas, Rect paper, Sketch doc, double scale) {
    if (_chunks.isEmpty) return;
    canvas.save();
    canvas.clipRect(paper, clipOp: ClipOp.difference);
    final ink = Color(doc.color);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    // Keep dark graphite visible against the dark desk.
    if (ink.computeLuminance() < .18) {
      pen
        ..color = const Color(0x66ffffff)
        ..strokeWidth = _diameter + 2 / scale;
      for (final path in _chunks) {
        canvas.drawPath(path, pen);
      }
    }
    pen
      ..color = ink.withValues(alpha: ink.a * doc.tipOpacity)
      ..strokeWidth = _diameter;
    for (final path in _chunks) {
      canvas.drawPath(path, pen);
    }
    canvas.restore();
  }
}
