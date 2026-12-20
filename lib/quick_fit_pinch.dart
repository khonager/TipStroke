import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/widgets.dart';

/// Reserve Fit for a decisive inward flick. Ordinary zoom takes priority.
class QuickFitPinch {
  double _startSpan = 0, _minimum = 0, _span = 0;
  Duration _started = Duration.zero, _contractedAt = Duration.zero;

  void begin(double span, Duration time) {
    _startSpan = _minimum = _span = span;
    _started = _contractedAt = time;
  }

  void update(double span, Duration time) {
    if (_startSpan <= 0) return;
    // A zoom that changes direction is a manual adjustment, even if the
    // fingers end up close together. Allow a little tracking jitter.
    if (span > _minimum * 1.05 + 2) {
      cancel();
      return;
    }
    _span = span;
    if (span < _minimum) {
      _minimum = span;
      _contractedAt = time;
    }
  }

  void cancel() => _startSpan = 0;

  bool finish(Duration time) {
    final elapsed = time - _started, sinceContraction = time - _contractedAt;
    final fit =
        _startSpan > 0 &&
        _span > 0 &&
        _startSpan - _span >= 64 &&
        _span <= _startSpan * .50 &&
        _span <= _minimum * 1.04 &&
        elapsed >= const Duration(milliseconds: 1) &&
        elapsed <= const Duration(milliseconds: 220) &&
        sinceContraction >= Duration.zero &&
        sinceContraction <= const Duration(milliseconds: 60);
    cancel();
    return fit;
  }
}

/// Observes touch spans without competing with an overlay's navigation
/// recognizer. Keep the span across rebuilds as the camera moves.
class QuickFitSurface extends StatefulWidget {
  const QuickFitSurface({
    super.key,
    required this.child,
    required this.fit,
    required this.interrupt,
  });

  final Widget child;
  final VoidCallback fit, interrupt;

  @override
  State<QuickFitSurface> createState() => _QuickFitSurfaceState();
}

class _QuickFitSurfaceState extends State<QuickFitSurface> {
  final pinch = QuickFitPinch();
  final contacts = <int, Offset>{};
  bool touchOnly = true;
  double get span => (contacts.values.first - contacts.values.last).distance;

  void finish(PointerEvent e) {
    if (contacts.remove(e.pointer) == null) return;
    if (e is PointerUpEvent &&
        contacts.length == 1 &&
        pinch.finish(e.timeStamp)) {
      widget.fit();
    }
    pinch.cancel();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) {
      widget.interrupt();
      if (contacts.isEmpty) touchOnly = true;
      contacts[e.pointer] = e.position;
      touchOnly =
          touchOnly &&
          e.kind == PointerDeviceKind.touch &&
          contacts.length <= 2;
      if (touchOnly && contacts.length == 2) {
        pinch.begin(span, e.timeStamp);
      } else {
        pinch.cancel();
      }
    },
    onPointerMove: (e) {
      if (!contacts.containsKey(e.pointer)) return;
      contacts[e.pointer] = e.position;
      if (contacts.length == 2) pinch.update(span, e.timeStamp);
    },
    onPointerCancel: finish,
    onPointerUp: finish,
    child: widget.child,
  );
}
