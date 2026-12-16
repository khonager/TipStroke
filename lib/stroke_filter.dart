import 'dart:math' as math;
import 'dart:ui';

/// A time-based stabilizer for comparing against the same unfiltered round nib.
class StrokeFilter {
  Offset? _point, _rawPoint;
  double speed = 0;
  Duration? _time;

  void start(Offset point, Duration time) {
    _point = _rawPoint = point;
    speed = 0;
    _time = time;
  }

  Offset sample(Offset point, Duration time, {double milliseconds = 48}) {
    final previous = _point;
    final lastTime = _time;
    if (previous == null || lastTime == null) {
      start(point, time);
      return point;
    }
    final elapsed = math.max(0, (time - lastTime).inMicroseconds);
    if (elapsed > 0) speed = (point - _rawPoint!).distance * 1000000 / elapsed;
    _rawPoint = point;
    if (milliseconds <= 0) {
      _point = point;
      _time = time;
      return point;
    }
    final weight = 1 - math.exp(-elapsed / (milliseconds * 1000));
    _point = Offset.lerp(previous, point, weight)!;
    _time = time;
    return _point!;
  }
}

/// Only widen the pencil to an angle supported by three consecutive samples.
/// A bad high reading can otherwise paint a wide, irreversible mark. Narrow
/// immediately on return to the point, including at the start of a new stroke.
class PencilTiltFilter {
  double _older = 0, _previous = 0, _value = 0;

  double start(double tilt) {
    _older = _previous = _value = 0;
    return sample(tilt);
  }

  double sample(double tilt) {
    if (!tilt.isFinite || tilt < 0 || tilt > math.pi / 2) tilt = 0;
    final confirmed = math.min(tilt, math.min(_previous, _older));
    _older = _previous;
    _previous = tilt;
    final rise = confirmed - _value;
    return _value = rise > 0 && rise < .08
        ? _value + rise * .4
        : confirmed;
  }
}
