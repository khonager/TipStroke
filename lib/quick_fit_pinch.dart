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
