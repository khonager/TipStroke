/// A short inward two-finger flick. Mirrors the original TipStroke gesture.
class QuickFitPinch {
  double _startSpan = 0, _minimum = 0, _span = 0;
  Duration _started = Duration.zero, _contractedAt = Duration.zero;

  void begin(double span, Duration time) {
    _startSpan = _minimum = _span = span;
    _started = _contractedAt = time;
  }

  void update(double span, Duration time) {
    if (_startSpan <= 0) return;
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
        _span <= _startSpan * .68 &&
        _span <= _minimum * 1.06 &&
        elapsed >= const Duration(milliseconds: 1) &&
        elapsed <= const Duration(milliseconds: 280) &&
        sinceContraction >= Duration.zero &&
        sinceContraction <= const Duration(milliseconds: 90);
    cancel();
    return fit;
  }
}
