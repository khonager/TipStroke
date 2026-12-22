import 'app_accents.dart' show AppAccents;
import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Screen-space feedback only. A stationary point needs no animation frames.
class LaserPointer extends ChangeNotifier {
  LaserPointer(TickerProvider vsync) {
    _ticker = vsync.createTicker(_fade);
  }

  static const lifetime = Duration(milliseconds: 750);
  late final Ticker _ticker;
  final _trail = Queue<({Offset point, Duration time, int stroke})>();
  int _stroke = 0;
  Offset? _point;
  Duration _now = Duration.zero;

  bool get visible => _point != null || _trail.isNotEmpty;

  void start(Offset point) {
    _stroke++;
    _point = point;
    notifyListeners();
  }

  void move(Offset point) {
    final previous = _point;
    if (previous == null || previous == point) return;
    _point = point;
    if (_trail.isEmpty || _trail.last.stroke != _stroke) _add(previous);
    _add(point);
    notifyListeners();
  }

  void release() {
    final point = _point;
    if (point == null) return;
    _point = null;
    if (_trail.isEmpty || _trail.last.stroke != _stroke) _add(point);
    notifyListeners();
  }

  void _add(Offset point) {
    if (!_ticker.isActive) {
      _now = Duration.zero;
      _ticker.start();
    }
    _trail.add((point: point, time: _now, stroke: _stroke));
    if (_trail.length > 512) _trail.removeFirst();
  }

  void _fade(Duration elapsed) {
    _now = elapsed;
    while (_trail.isNotEmpty && elapsed - _trail.first.time >= lifetime) {
      _trail.removeFirst();
    }
    if (_trail.isEmpty) _ticker.stop();
    notifyListeners();
  }

  void clear() {
    if (!visible) return;
    _ticker.stop();
    _trail.clear();
    _point = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

class LaserPainter extends CustomPainter {
  LaserPainter(this.laser) : super(repaint: laser);
  final LaserPointer laser;

  @override
  void paint(Canvas canvas, Size size) {
    const red = AppAccents.laser;
    final paint = Paint()..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    // Fill each gesture once. Adjacent translucent caps would accumulate
    // extra red at every input sample, particularly on a slow drag.
    var stroke = -1;
    final points = <Offset>[];
    final radii = <double>[];
    void flush() {
      if (points.isEmpty) return;
      final strength = radii.last / 2;
      paint.color = red.withValues(alpha: strength);
      if (points.length == 1) {
        canvas.drawCircle(points.first, radii.first, paint);
        return;
      }
      final path = Path();
      for (var i = 1; i < points.length; i++) {
        final a = points[i - 1], b = points[i];
        final delta = b - a;
        if (delta.distanceSquared == 0) continue;
        final n = Offset(-delta.dy, delta.dx) / delta.distance;
        final start = n * radii[i - 1], end = n * radii[i];
        // Clockwise winding, including joins, keeps overlaps filled.
        path.addPolygon([a - start, b - end, b + end, a + start], true);
        path.addOval(Rect.fromCircle(center: a, radius: radii[i - 1]));
      }
      path.addOval(Rect.fromCircle(center: points.last, radius: radii.last));
      canvas.drawPath(path, paint);
    }

    for (final sample in laser._trail) {
      if (sample.stroke != stroke) {
        flush();
        points.clear();
        radii.clear();
        stroke = sample.stroke;
      }
      final age =
          (laser._now - sample.time).inMicroseconds /
          LaserPointer.lifetime.inMicroseconds;
      points.add(sample.point);
      radii.add(2 * (1 - age));
    }
    flush();
    if (laser._point case final point?) {
      canvas.drawCircle(point, 11, paint..color = AppAccents.laserGlow);
      canvas.drawCircle(point, 6, paint..color = red);
      canvas.drawCircle(point, 2.5, paint..color = Colors.white);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(LaserPainter oldDelegate) => oldDelegate.laser != laser;
}
