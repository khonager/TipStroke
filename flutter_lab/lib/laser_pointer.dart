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
  final _trail = Queue<({Offset from, Offset to, Duration time})>();
  Offset? _point;
  Duration _now = Duration.zero;

  bool get visible => _point != null || _trail.isNotEmpty;

  void start(Offset point) {
    _point = point;
    notifyListeners();
  }

  void move(Offset point) {
    final previous = _point;
    if (previous == null || previous == point) return;
    _add(previous, point);
    _point = point;
  }

  void release() {
    final point = _point;
    if (point == null) return;
    _point = null;
    _add(point, point);
  }

  void _add(Offset from, Offset to) {
    if (!_ticker.isActive) {
      _now = Duration.zero;
      _ticker.start();
    }
    _trail.add((from: from, to: to, time: _now));
    if (_trail.length > 512) _trail.removeFirst();
    notifyListeners();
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
    const red = Color(0xffff233c);
    final paint = Paint()..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final segment in laser._trail) {
      final age =
          (laser._now - segment.time).inMicroseconds /
          LaserPointer.lifetime.inMicroseconds;
      paint.color = red.withValues(alpha: 1 - age);
      if (segment.from == segment.to) {
        canvas.drawCircle(segment.to, 5 * (1 - age), paint);
      } else {
        paint.strokeWidth = 4 * (1 - age);
        canvas.drawLine(segment.from, segment.to, paint);
      }
    }
    if (laser._point case final point?) {
      canvas.drawCircle(point, 11, paint..color = const Color(0x55ff233c));
      canvas.drawCircle(point, 6, paint..color = red);
      canvas.drawCircle(point, 2.5, paint..color = Colors.white);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(LaserPainter oldDelegate) => oldDelegate.laser != laser;
}
