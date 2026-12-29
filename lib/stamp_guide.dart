import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'brush_catalog.dart';
import 'sketch.dart';

/// Transient, primary-shape feedback for input still in ProcessingTrail.
/// Only the editor painter sees this atlas. No tile, pigment or random
/// generator state is advanced here.
class StampGuide {
  static const _side = 48;
  static const _limit = 96;
  Image? _atlas;
  Object? _identity;
  final _transforms = Float32List(4 * _limit);
  final _sources = Float32List(4 * _limit);
  final _tints = Int32List(_limit);

  void clear() {
    _atlas?.dispose();
    _atlas = null;
    _identity = null;
  }

  // Sample already decoded coverage at a fixed cost even if the real mask
  // and brush diameter are huge. Batch equal alpha values into point runs.
  Image? _mask(LibraryBrush tip) {
    final key = (
      tip.shape,
      tip.shapePixels,
      tip.shapeWidth,
      tip.shapeHeight,
      tip.aspect,
      tip.edgeHardness,
      tip.smoothShape,
    );
    if (key == _identity) return _atlas;
    clear();
    _identity = key;
    if (tip.shape == 'IMAGE' && tip.shapePixels == null) return null;
    final groups = <int, List<double>>{};
    final square = tip.shape == 'IMAGE' || tip.shape == 'SQUARE';
    final aspect = tip.aspect * (tip.shape == 'OVAL' ? .5 : 1);
    final hardness = tip.edgeHardness;
    for (int y = 0; y < _side; y++) {
      final v = ((y + .5) * 2 / _side - 1) / aspect;
      if (v.abs() > 1) continue;
      for (int x = 0; x < _side; x++) {
        final u = (x + .5) * 2 / _side - 1;
        final d = square
            ? math.max(u.abs(), v.abs())
            : math.sqrt(u * u + v * v);
        if (d >= 1) continue;
        var a = tip.shapeAt(u, v);
        if (d > hardness) {
          final f = (1 - d) / (1 - hardness);
          a *= f * f * (3 - 2 * f);
        }
        final level = (a * 31).round();
        if (level == 0) continue;
        (groups[level] ??= [])
          ..add(x + .5)
          ..add(y + .5);
      }
    }
    if (groups.isEmpty) return null;
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder);
    final paint = Paint()
      ..isAntiAlias = false
      ..strokeWidth = 1;
    groups.forEach((level, points) {
      paint.color = Color.fromARGB((level * 255 / 31).round(), 255, 255, 255);
      canvas.drawRawPoints(
        PointMode.points,
        Float32List.fromList(points),
        paint,
      );
    });
    final picture = recorder.endRecording();
    try {
      return _atlas = picture.toImageSync(_side, _side);
    } finally {
      picture.dispose();
    }
  }

  // toImageSync records deferred raster work. No async callback or extra
  // repaint is required and no stale image can arrive after cancellation.
  bool paint(
    Canvas canvas,
    Sketch doc,
    Offset start,
    double scale,
    List<RevealPoint> waiting,
  ) {
    if (waiting.isEmpty || !doc.canTraceInk || !scale.isFinite || scale <= 0) {
      return false;
    }
    final tip = doc.activeBrush!;
    final motion = tip.dynamics!;
    final image = _mask(tip);
    if (image == null) return false;
    final diameter = doc.contactDiameter;
    final minimum = math.min(1.0, diameter * .25);
    final spacing = math.max(minimum, diameter * tip.spacing.clamp(.02, 2));
    final ink = Color(doc.color);
    final seed = doc.guideSeed;
    var mark = doc.guideIndex;
    var until = doc.guideSpacing;
    var pressure = doc.guidePressure;
    var previous = start;
    int count = 0;
    int attempts = 0;
    // Reconstruct only nominal stations, pressure, taper and bearing.
    // A partial segment can start out of phase. The exact renderer owns
    // scattering, impression counts, secondary masks, grain and color mixing.
    for (final sample in waiting) {
      final delta = sample.point - previous;
      final length = delta.distance;
      final angle =
          tip.angle +
          (motion.followDirection
              ? delta.direction * (motion.pathRotation ?? 1)
              : 0);
      final taper =
          tip.widthAtSpeed(sample.speed, diameter) *
          (1 + tip.tiltSize * (sample.tilt / 1.2).clamp(0, 1));
      while (until <= length) {
        // Keep the newest input responsive on very dense paths. Request
        // the continuous lightweight trace instead of an incomplete atlas.
        if (++attempts > _limit) return false;
        final t = length == 0 ? 1.0 : until / length;
        final p = pressure + (sample.pressure - pressure) * t;
        final factor = motion.interval(seed, mark++, p, sample.speed);
        until += math.max(minimum, spacing * factor);
        final alpha = ink.a * tip.opacityAt(p) * tip.flow;
        if (alpha <= 0) continue;
        // Limit only the on-screen proxy footprint. Spacing still uses
        // the full document diameter at every zoom.
        final width = math.min(144 / scale, diameter * taper * tip.widthAt(p));
        if (width <= 0) continue;
        final x = previous.dx + delta.dx * t;
        final y = previous.dy + delta.dy * t;
        final c = math.cos(angle) * width / _side;
        final s = math.sin(angle) * width / _side;
        final j = count * 4;
        _transforms[j] = c;
        _transforms[j + 1] = s;
        _transforms[j + 2] = x - (c - s) * (_side / 2);
        _transforms[j + 3] = y - (c + s) * (_side / 2);
        _sources[j + 2] = _sources[j + 3] = _side.toDouble();
        _tints[count++] = ink.withValues(alpha: .55 * alpha).toARGB32();
      }
      until -= length;
      pressure = sample.pressure;
      previous = sample.point;
    }
    if (count == 0) return false;
    canvas.save();
    if (doc.region case final region?) canvas.clipPath(region.path);
    canvas.drawRawAtlas(
      image,
      Float32List.sublistView(_transforms, 0, count * 4),
      Float32List.sublistView(_sources, 0, count * 4),
      Int32List.sublistView(_tints, 0, count),
      BlendMode.modulate,
      null,
      Paint()
        ..filterQuality = tip.smoothShape
            ? FilterQuality.low
            : FilterQuality.none,
    );
    canvas.restore();
    return true;
  }
}
