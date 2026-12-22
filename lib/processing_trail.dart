import 'app_accents.dart' show AppAccents;
import 'dart:ui';

import 'package:flutter/scheduler.dart';

import 'sketch.dart';

/// Let the compositor present the last completed ink and a thin guide to the
/// remaining input before spending another frame's budget on rasterization.
class ProcessingTrail {
  ProcessingTrail(this.repaint, {this.budgetMicros = 8000});
  final VoidCallback repaint;
  final int budgetMicros;
  final _watch = Stopwatch();
  final _waiting = <RevealPoint>[];
  int _revision = 0;
  bool _scheduled = false;
  Sketch? _owner;

  void add(Sketch doc, RevealPoint sample) {
    if (_owner != doc) clear();
    _owner = doc;
    if (_watch.elapsedMicroseconds < budgetMicros && _waiting.isEmpty) {
      _apply(doc, sample);
    } else {
      // Preserve every sample and bound both memory and the work at lift.
      if (_waiting.length == 4) _apply(doc, _waiting.removeAt(0));
      _waiting.add(sample);
    }
    _schedule();
  }

  void _apply(Sketch doc, RevealPoint sample) {
    _watch.start();
    doc.strokeSpeed = sample.speed;
    doc.extend(sample.point, sample.pressure, sample.tilt, sample.direction);
    _watch.stop();
  }

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    final revision = _revision;
    SchedulerBinding.instance.ensureVisualUpdate();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (_revision != revision) return;
      _scheduled = false;
      _watch.reset();
      if (_waiting.isEmpty) return;
      final doc = _owner!;
      if (!doc.wetStroke) {
        clear();
        return;
      }
      do {
        _apply(doc, _waiting.removeAt(0));
      } while (_waiting.isNotEmpty &&
          _watch.elapsedMicroseconds < budgetMicros);
      repaint();
      _schedule();
    });
  }

  void finish() {
    final doc = _owner;
    if (doc != null && doc.wetStroke) {
      for (final sample in _waiting) {
        _apply(doc, sample);
      }
    }
    clear();
  }

  void clear() {
    _revision++;
    _owner = null;
    _waiting.clear();
    _watch.reset();
    _scheduled = false;
  }

  void paint(Canvas canvas, double scale) {
    if (_waiting.isEmpty) return;
    final start = _owner?.wetEndpoint;
    if (start == null) return;
    final path = Path()..moveTo(start.dx, start.dy);
    for (final s in _waiting) {
      path.lineTo(s.point.dx, s.point.dy);
    }
    final pen = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3 / scale
      ..color = const Color(0x88131926);
    canvas.drawPath(path, pen);
    pen
      ..strokeWidth = 1.4 / scale
      ..color = AppAccents.processingTrail;
    canvas.drawPath(path, pen);
  }
}
