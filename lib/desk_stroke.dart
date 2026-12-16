import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

typedef _SoftFootprint = ({
  Offset center,
  Rect bounds,
  double rx,
  double ry,
  double angle,
  Paint paint,
});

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

  bool get started => _chunks.isNotEmpty || _soft.isNotEmpty;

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
    _soft.clear();
    _profile = null;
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

  // Airbrushes keep the strongest coverage at each point. Soft ink instead
  // accumulates pigment with every stamp. Keep both previews transient.
  final _soft = Queue<_SoftFootprint>();
  bool _maximum = false;
  (double, bool, int, int?)? _profile;

  void softDab(
    Offset center,
    double rx,
    double ry,
    double angle, {
    required double hardness,
    required bool gaussian,
    required double amount,
    required int? buildupInk,
  }) {
    _maximum = buildupInk == null;
    final level = (255 * amount).round().clamp(0, 255);
    if (level == 0 || rx <= 0 || ry <= 0) return;
    final profile = (hardness, gaussian, level, buildupInk);
    final Paint paint;
    if (_profile == profile && _soft.isNotEmpty) {
      paint = _soft.last.paint;
    } else {
      _profile = profile;
      final colors = <Color>[];
      final stops = <double>[];
      final start = gaussian ? 0.0 : hardness;
      if (start > 0) {
        stops.add(0);
        colors.add(Color.fromARGB(255, level, level, level));
      }
      const tail = .006737946999085467;
      for (var i = 0; i <= 24; i++) {
        final t = i / 24;
        final d = start + (1 - start) * t;
        final falloff = gaussian
            ? (math.exp(-5 * d * d) - tail) / (1 - tail)
            : (1 - t) * (1 - t);
        final intensity = (level * falloff).round();
        stops.add(d);
        colors.add(
          buildupInk == null
              ? Color.fromARGB(255, intensity, intensity, intensity)
              : Color(buildupInk)
                    .withAlpha((intensity * (buildupInk >>> 24) / 255).round()),
        );
      }
      paint = Paint()
        ..blendMode = _maximum ? BlendMode.lighten : BlendMode.srcOver
        ..shader = Gradient.radial(Offset.zero, 1, colors, stops);
    }
    if (_soft.length == 4 * _limit) _soft.removeFirst();
    _soft.add((
      center: center,
      bounds: Rect.fromCircle(center: center, radius: math.max(rx, ry)),
      rx: rx,
      ry: ry,
      angle: angle,
      paint: paint,
    ));
  }

  void _paintSoft(Canvas canvas, Color ink) {
    final clip = canvas.getLocalClipBounds();
    Rect bounds = Rect.zero;
    for (final dab in _soft) {
      final area = dab.bounds;
      if (!area.overlaps(clip)) continue;
      bounds = bounds.isEmpty ? area : bounds.expandToInclude(area);
    }
    if (bounds.isEmpty) return;
    // Build low-flow particles on transparency just like a paint layer.
    // For single coverage, combine opaque greys by maximum intensity
    // and convert the red channel to alpha once when compositing.
    final layer = Paint();
    if (_maximum) {
      layer.colorFilter = ColorFilter.matrix([
        0, 0, 0, 0, ink.r * 255, // red
        0, 0, 0, 0, ink.g * 255, // green
        0, 0, 0, 0, ink.b * 255, // blue
        ink.a, 0, 0, 0, 0, // alpha
      ]);
    }
    canvas.saveLayer(bounds.intersect(clip), layer);
    for (final dab in _soft) {
      if (!dab.bounds.overlaps(clip)) continue;
      canvas.save();
      canvas.translate(dab.center.dx, dab.center.dy);
      if (dab.angle != 0) canvas.rotate(dab.angle);
      canvas.scale(dab.rx, dab.ry);
      canvas.drawCircle(Offset.zero, 1, dab.paint);
      canvas.restore();
    }
    canvas.restore();
  }

  void paint(Canvas canvas, Rect paper, Color ink, double opacity) {
    if (!started) return;
    canvas.save();
    canvas.clipRect(paper, clipOp: ClipOp.difference);
    // Keep near-black ink legible without adding a wider outline.
    final tint = ink.computeLuminance() < .05
        ? Color.lerp(ink, const Color(0xffffffff), .22)!
        : ink;
    if (_soft.isNotEmpty) _paintSoft(canvas, ink);
    final pen = Paint()..color = tint.withValues(alpha: ink.a * opacity);
    for (final path in _chunks) {
      canvas.drawPath(path, pen);
    }
    canvas.restore();
  }
}
