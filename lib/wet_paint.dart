part of 'sketch.dart';

/// One well per symmetry copy. Accumulate the previous impression while its
/// coverage is already in registers. Read only pre-stroke pigment, so neither
/// overlapping stamps nor the order of visiting sparse tiles can feed back
/// the same freshly deposited paint. No extra surface or second mask pass.
class _PaintReservoir {
  double? _previous;
  double _fresh = 0, _carried = 0;
  double _red = 0, _green = 0, _blue = 0;
  double _area = 0, _mass = 0, _r = 0, _g = 0, _b = 0;
  double _grade = 0, _pull = 0;
  double deposit = 1;

  @pragma('vm:prefer-inline')
  double texture(double a) =>
      _grade == 0 ? a : a + _grade * a * (1 - a) * (2 * a - 1);

  @pragma('vm:prefer-inline')
  void sample(int color, double weight) {
    _area += weight;
    final alpha = color >>> 24;
    if (alpha == 0 || _pull == 0) return;
    final m = weight * alpha;
    _mass += m;
    _r += m * (color >>> 16 & 255);
    _g += m * (color >>> 8 & 255);
    _b += m * (color & 255);
  }

  int begin(
    StampDynamics d,
    int paint,
    double pressure,
    double diameter,
    double travel,
    int index,
    int seed,
    double flow,
  ) {
    final charge = d.value('charge');
    final attack = d.value('attack') * pressure.clamp(0.0, 1.0);
    final water =
        (d.value('dilution') +
                d.value('wetVariation') *
                    (2 * StampDynamics.noise(seed ^ index, 71) - 1))
            .clamp(0.0, 1.0);
    _grade = d.value('grade');
    _pull = d.value('pull');
    final previous = _previous;
    _previous = travel;
    if (previous == null) {
      _fresh = .25 + .75 * charge;
    } else if (_area > 0) {
      // Length is measured in diameters rather than pointer events. These
      // response scales are TipStroke's own, not vendor-calibrated constants.
      final distance =
          math.max(0.0, travel - previous) / math.max(1.0, diameter);
      final release = distance * flow * (1 + attack);
      _fresh *= math.exp(-release / (1 + 15 * charge));
      _carried *= math.exp(-release / (1 + _pull));
      if (_mass > 0) {
        final coverage = _mass / (255 * _area);
        final exchange = coverage * (1 - math.exp(-4 * distance * _pull));
        final retained = _carried * (1 - exchange);
        _carried = retained + exchange;
        if (exchange > 0) {
          final fraction = exchange / _carried;
          _red += (_r / _mass - _red) * fraction;
          _green += (_g / _mass - _green) * fraction;
          _blue += (_b / _mass - _blue) * fraction;
        }
      }
    }
    _area = _mass = _r = _g = _b = 0;
    final available = _fresh + _carried;
    deposit = (1 - .9 * water) * math.min(1.0, available * (1 + attack));
    if (_carried == 0) return paint;
    int channel(int shift, double picked) =>
        (((paint >>> shift & 255) * _fresh + picked * _carried) / available)
            .round()
            .clamp(0, 255);
    return (paint & 0xff000000) |
        channel(16, _red) << 16 |
        channel(8, _green) << 8 |
        channel(0, _blue);
  }
}
