import 'dart:math' as math;
import 'dart:ui';
import 'photo_layer.dart';

/// Alignment targets stay fixed while the user moves the selected image.
class PhotoSnapping {
  PhotoSnapping(Rect canvas, Iterable<PhotoLayer> others) {
    _addBounds(canvas);
    for (final other in others) {
      _angles.add(other.angle);
      _addBounds(other.documentBounds);
    }
  }

  final _xs = <double>[], _ys = <double>[], _angles = <double>[];

  void _addBounds(Rect r) {
    _xs.addAll([r.left, r.center.dx, r.right]);
    _ys.addAll([r.top, r.center.dy, r.bottom]);
  }

  PhotoLayer align(
    PhotoLayer raw,
    int step,
    double strength,
    double viewScale,
  ) {
    var nearest = (raw.angle / step).round() * step.toDouble();
    for (final target in _angles) {
      final angle = target + ((raw.angle - target) / 360).round() * 360;
      if ((angle - raw.angle).abs() < (nearest - raw.angle).abs())
        nearest = angle;
    }
    final rotated =
        (nearest - raw.angle).abs() < math.min(step * .3, .5 + 5 * strength)
        ? raw.positioned(raw.x, raw.y, raw.scale, nearest)
        : raw;
    final bounds = rotated.documentBounds;
    final tolerance = (2 + 16 * strength) / viewScale;
    double shift(List<double> points, List<double> targets) {
      var best = tolerance, delta = 0.0;
      for (final point in points) {
        for (final target in targets) {
          final distance = target - point;
          if (distance.abs() < best) {
            best = distance.abs();
            delta = distance;
          }
        }
      }
      return delta;
    }

    return rotated.positioned(
      raw.x + shift([bounds.left, bounds.center.dx, bounds.right], _xs),
      raw.y + shift([bounds.top, bounds.center.dy, bounds.bottom], _ys),
      raw.scale,
      rotated.angle,
    );
  }
}
