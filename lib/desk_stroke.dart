import 'dart:typed_data';
import 'dart:ui';

/// Transient document-space footprints. The brush emits them before clipping
/// to the page. A filled path keeps overlapping translucent dabs from building
/// up opacity and needs no off-page raster tiles.
class DeskStroke {
  static const _limit = 512;
  final _chunks = <Path>[];
  int _count = 0;
  final _matrix = Float64List(16)
    ..[10] = 1
    ..[15] = 1;
  static final _oval = Path()..addOval(const Rect.fromLTRB(-1, -1, 1, 1));
  static final _square = Path()..addRect(const Rect.fromLTRB(-1, -1, 1, 1));

  bool get started => _chunks.isNotEmpty;

  // A fast event can traverse the whole page between two exterior points.
  bool crosses(Rect paper, Offset from, Offset at) {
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

  void clear() {
    _chunks.clear();
    _count = 0;
  }

  Path get _next {
    if (_count++ % _limit == 0) {
      if (_chunks.length == 4) _chunks.removeAt(0);
      _chunks.add(Path());
    }
    return _chunks.last;
  }

  void dab(
    Offset center,
    double wide,
    double minor,
    double cs,
    double sn,
    bool square,
    double rounding,
  ) {
    final path = _next;
    if (!square && wide == minor) {
      path.addOval(Rect.fromCircle(center: center, radius: wide));
      return;
    }
    _matrix
      ..[0] = wide * cs
      ..[1] = wide * sn
      ..[4] = -minor * sn
      ..[5] = minor * cs;
    final shape = !square
        ? _oval
        : rounding <= 0 || rounding >= 1
        ? _square
        : (Path()..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTRB(-1, -1, 1, 1),
              Radius.circular(rounding),
            ),
          ));
    path.addPath(shape, center, matrix4: _matrix);
  }

  // Glass and pixel tools sweep a segment instead of emitting round dabs.
  void band(
    Size size,
    Offset a,
    Offset b,
    double r0,
    double r1, {
    bool square = false,
  }) {
    bool inside(Offset p, double r) =>
        p.dx >= r &&
        p.dy >= r &&
        p.dx <= size.width - r &&
        p.dy <= size.height - r;
    if (inside(a, r0) && inside(b, r1)) return;
    final path = _next;
    void cap(Offset p, double r) {
      final bounds = Rect.fromCircle(center: p, radius: r);
      if (square) {
        path.addRect(bounds);
      } else {
        path.addOval(bounds);
      }
    }

    cap(a, r0);
    if (a == b) return;
    cap(b, r1);
    final d = b - a;
    final n = square
        ? Offset(d.dy.sign, -d.dx.sign)
        : Offset(d.dy, -d.dx) / d.distance;
    path.addPolygon([a + n * r0, b + n * r1, b - n * r1, a - n * r0], true);
  }

  void paint(Canvas canvas, Rect paper, Color ink, double opacity) {
    if (_chunks.isEmpty) return;
    canvas.save();
    canvas.clipRect(paper, clipOp: ClipOp.difference);
    // Keep near-black ink legible without adding a wider outline.
    final tint = ink.computeLuminance() < .05
        ? Color.lerp(ink, const Color(0xffffffff), .22)!
        : ink;
    final pen = Paint()..color = tint.withValues(alpha: ink.a * opacity);
    for (final path in _chunks) {
      canvas.drawPath(path, pen);
    }
    canvas.restore();
  }
}
