import 'dart:ffi';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

typedef _Axes = Int64 Function(Uint32);
final _read = DynamicLibrary.process().providesSymbol('tipstroke_tablet_axes')
    ? DynamicLibrary.process().lookupFunction<_Axes, int Function(int)>(
        'tipstroke_tablet_axes',
        isLeaf: true,
      )
    : null;

({double tilt, double direction}) penAngles(PointerEvent event) {
  if (defaultTargetPlatform == TargetPlatform.linux &&
      (event.kind == PointerDeviceKind.stylus ||
          event.kind == PointerDeviceKind.invertedStylus)) {
    final axes = _read?.call(event.timeStamp.inMicroseconds);
    if (axes != null && axes >= 0) {
      // GDK normalizes each tilt axis to [-1, 1]. Flutter measures the pen
      // angle from the normal and the azimuth clockwise from the screen top.
      double slope(int value) => math.tan(
        ((value / 32767 - 1) * math.pi / 2).clamp(-1.57079, 1.57079),
      );
      final x = slope(axes >> 16), y = slope(axes & 0xffff);
      return (
        tilt: math.atan(math.sqrt(x * x + y * y)),
        direction: math.atan2(x, -y),
      );
    }
  }
  return (tilt: event.tilt.abs(), direction: event.orientation);
}
