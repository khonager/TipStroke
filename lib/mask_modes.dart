import 'dart:math' as math;

const maskModes = <int, String>{
  0: 'Normal',
  1: 'Multiply',
  2: 'Screen',
  4: 'Lighten',
  6: 'Difference',
  7: 'Subtract',
  8: 'Linear burn',
  9: 'Color dodge',
  10: 'Color burn',
  11: 'Overlay',
  19: 'Darken',
  20: 'Hard mix',
  26: 'Divide',
  27: 'Height',
  28: 'Linear height',
};
double mixMask(double a, double b, int mode) => switch (mode) {
  0 => b,
  2 => a + b - a * b,
  4 => math.max(a, b),
  6 => (a - b).abs(),
  7 => math.max(0.0, a - b),
  8 => math.max(0.0, a + b - 1),
  9 =>
    a == 0
        ? 0.0
        : b == 1
        ? 1.0
        : math.min(1.0, a / (1 - b)),
  10 =>
    a == 1
        ? 1.0
        : b == 0
        ? 0.0
        : math.max(0.0, 1 - (1 - a) / b),
  11 => a < .5 ? 2 * a * b : 1 - 2 * (1 - a) * (1 - b),
  19 => math.min(a, b),
  20 => a + b >= 1 ? 1.0 : 0.0,
  26 => b == 0 ? 1.0 : math.min(1.0, a / b),
  27 => a * b / (a + b - a * b + 1e-10),
  28 => (a + 2 * b - 1).clamp(0.0, 1.0) * a,
  _ => a * b,
};
