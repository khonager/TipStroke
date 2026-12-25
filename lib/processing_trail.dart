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
  int? _contact;
  bool _current(Sketch doc) => _owner == doc && doc.contactId == _contact;
  VoidCallback? _commit;
  bool get releasing => _commit != null;
  bool get pending => _waiting.isNotEmpty;
  bool _yielded = false;
  bool get sliced => _yielded && pending;
  int get _budget {
    final hz =
        SchedulerBinding
            .instance
            .platformDispatcher
            .implicitView
            ?.display
            .refreshRate ??
        60;
    return hz > 60
        ? (500000 / hz).round().clamp(0, budgetMicros)
        : budgetMicros;
  }

  // The caller has already ended input. The final point is still part of the
  // same undo transaction. An intervening edit can force a synchronous drain.
  void release(VoidCallback commit, {RevealPoint? endpoint}) {
    assert(pending && !releasing);
    if (endpoint != null) {
      // doc.strokeSpeed can still belong to an earlier slice.
      _waiting.add((
        point: endpoint.point,
        pressure: endpoint.pressure,
        tilt: endpoint.tilt,
        direction: endpoint.direction,
        speed: _waiting.last.speed,
        micros: endpoint.micros,
      ));
    }
    _commit = commit;
    _schedule();
  }

  // Reuse the initial sample only as a continuation marker. It must
  // never be submitted as a second extend or change the captured path.
  void contact(Sketch doc, RevealPoint sample,
      void Function(bool Function()) stamp) {
    assert(!pending);
    clear();
    final budget = _budget;
    _watch.start();
    stamp(() => _watch.elapsedMicroseconds >= budget);
    _watch.stop();
    if (!doc.hasPendingStamps) {
      _watch.reset();
      return;
    }
    _owner = doc;
    _contact = doc.contactId;
    _yielded = true;
    _waiting.add(sample);
    _schedule();
  }

  void add(Sketch doc, RevealPoint sample) {
    if (!_current(doc)) clear();
    _contact = doc.contactId;
    _owner = doc;
    final budget = _budget;
    if (_waiting.isEmpty && _watch.elapsedMicroseconds < budget) {
      if (!_apply(doc, sample, budget)) _waiting.add(sample);
    } else {
      // Short input bursts can arrive in a single platform packet. Preserve
      // every point, with backpressure at a fixed upper bound.
      final limit = doc.activeBrush?.usesStamps == true ? 32 : 4;
      if (_waiting.length >= limit) _apply(doc, _waiting.removeAt(0), null);
      _waiting.add(sample);
    }
    _schedule();
  }

  bool _apply(Sketch doc, RevealPoint sample, int? budget) {
    _watch.start();
    bool spent() => _watch.elapsedMicroseconds >= budget!;
    final deadline = budget == null ? null : spent;
    doc.strokeSpeed = sample.speed;
    if (doc.hasPendingStamps) {
      doc.resumeStamps(deadline);
    } else {
      doc.extend(
        sample.point,
        sample.pressure,
        sample.tilt,
        sample.direction,
        deadline: deadline,
      );
    }
    _watch.stop();
    if (doc.hasPendingStamps) _yielded = true;
    return !doc.hasPendingStamps;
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
      if (!_current(doc) || !doc.wetStroke) {
        clear();
        return;
      }
      final budget = _budget;
      do {
        if (!_apply(doc, _waiting.first, budget)) break;
        _waiting.removeAt(0);
      } while (_waiting.isNotEmpty && _watch.elapsedMicroseconds < budget);
      if (!pending && releasing) {
        finish();
      } else {
        repaint();
        _schedule();
      }
    });
  }

  void finish() {
    final doc = _owner;
    if (doc != null && _current(doc) && doc.wetStroke) {
      for (final sample in _waiting) {
        _apply(doc, sample, null);
      }
    }
    final commit = doc != null && _current(doc) && doc.wetStroke
        ? _commit
        : null;
    clear();
    commit?.call();
  }

  void clear() {
    _revision++;
    _commit = null;
    _yielded = false;
    _contact = null;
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
    if (_waiting.length == 1 && start == _waiting.first.point) {
      canvas.drawCircle(start, 3 / scale, pen);
    }
  }
}
