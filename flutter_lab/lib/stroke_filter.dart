import 'dart:math' as math;
import 'dart:ui';

/// A time-based stabilizer for comparing against the same unfiltered round nib.
class StrokeFilter {
  Offset? _point;
  Duration? _time;

  void start(Offset point, Duration time) {
    _point = point;
    _time = time;
  }

  Offset sample(Offset point, Duration time) {
    final previous = _point;
    final lastTime = _time;
    if (previous == null || lastTime == null) {
      start(point, time);
      return point;
    }
    final elapsed = math.max(0, (time - lastTime).inMicroseconds);
    final weight = 1 - math.exp(-elapsed / 48000);
    _point = Offset.lerp(previous, point, weight)!;
    _time = time;
    return _point!;
  }
}
