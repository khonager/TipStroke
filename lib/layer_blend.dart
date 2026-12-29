import 'dart:math' as math;
import 'dart:typed_data';

/// Serialized names match the Kotlin document model. RGB inputs and outputs are
/// straight (unpremultiplied) sRGB; the blend stage operates before source-over.
enum LayerBlendMode {
  normal('NORMAL', 'Normal'),
  multiply('MULTIPLY', 'Multiply'),
  darken('DARKEN', 'Darken'),
  colorBurn('COLOR_BURN', 'Color Burn'),
  lighten('LIGHTEN', 'Lighten'),
  screen('SCREEN', 'Screen'),
  colorDodge('COLOR_DODGE', 'Color Dodge'),
  add('ADD', 'Add'),
  overlay('OVERLAY', 'Overlay'),
  softLight('SOFT_LIGHT', 'Soft Light'),
  hardLight('HARD_LIGHT', 'Hard Light'),
  difference('DIFFERENCE', 'Difference'),
  exclusion('EXCLUSION', 'Exclusion'),
  hue('HUE', 'Hue'),
  saturation('SATURATION', 'Saturation'),
  color('COLOR', 'Color'),
  luminosity('LUMINOSITY', 'Luminosity');

  const LayerBlendMode(this.storage, this.label);
  final String storage, label;

  static LayerBlendMode fromStorage(String name) => values.firstWhere(
    (mode) => mode.storage == name,
    orElse: () => throw FormatException('Unsupported layer blend mode: $name'),
  );
}

typedef _Rgb = (double, double, double);

double _lum(_Rgb c) => .3 * c.$1 + .59 * c.$2 + .11 * c.$3;
double _min(_Rgb c) => math.min(c.$1, math.min(c.$2, c.$3));
double _max(_Rgb c) => math.max(c.$1, math.max(c.$2, c.$3));
double _sat(_Rgb c) => _max(c) - _min(c);

_Rgb _withSat(_Rgb c, double target) {
  final lo = _min(c), span = _max(c) - lo;
  if (span == 0) return (0, 0, 0);
  final scale = target / span;
  return ((c.$1 - lo) * scale, (c.$2 - lo) * scale, (c.$3 - lo) * scale);
}

_Rgb _withLum(_Rgb c, double target) {
  final delta = target - _lum(c);
  var shifted = (c.$1 + delta, c.$2 + delta, c.$3 + delta);
  final lo = _min(shifted), hi = _max(shifted);
  double correct(double v) {
    if (lo < 0 && target > lo)
      v = target + (v - target) * target / (target - lo);
    if (hi > 1 && hi > target)
      v = target + (v - target) * (1 - target) / (hi - target);
    return v;
  }

  return (correct(shifted.$1), correct(shifted.$2), correct(shifted.$3));
}

double _hardLight(double b, double s) =>
    s <= .5 ? 2 * s * b : 1 - 2 * (1 - b) * (1 - s);

double _separable(double b, double s, LayerBlendMode mode) => switch (mode) {
  LayerBlendMode.normal => s,
  LayerBlendMode.multiply => b * s,
  LayerBlendMode.darken => math.min(b, s),
  LayerBlendMode.colorBurn =>
    b == 1
        ? 1
        : s == 0
        ? 0
        : 1 - math.min(1, (1 - b) / s),
  LayerBlendMode.lighten => math.max(b, s),
  LayerBlendMode.screen => b + s - b * s,
  LayerBlendMode.colorDodge =>
    b == 0
        ? 0
        : s == 1
        ? 1
        : math.min(1, b / (1 - s)),
  LayerBlendMode.overlay => _hardLight(s, b),
  LayerBlendMode.hardLight => _hardLight(b, s),
  LayerBlendMode.softLight =>
    s <= .5
        ? b - (1 - 2 * s) * b * (1 - b)
        : b +
              (2 * s - 1) *
                  ((b <= .25 ? ((16 * b - 12) * b + 4) * b : math.sqrt(b)) - b),
  LayerBlendMode.difference => (b - s).abs(),
  LayerBlendMode.exclusion => b + s - 2 * b * s,
  _ => throw StateError('This blend mode operates on RGB jointly'),
};

int compositeLayerPixel(
  int dest,
  int src,
  double opacity,
  LayerBlendMode mode,
) {
  final sa = (src >>> 24) / 255 * opacity;
  if (sa == 0) return dest;
  final da = (dest >>> 24) / 255;
  if (da == 0) {
    final alpha = (sa * 255).round();
    return alpha == 0 ? 0 : (alpha << 24) | (src & 0xffffff);
  }
  if (mode == LayerBlendMode.normal && sa == 1) return src;
  final plus = mode == LayerBlendMode.add;
  final alpha = plus ? math.min(1.0, sa + da) : sa + da * (1 - sa);
  if ((alpha * 255).round() == 0) return 0;
  double channel(int color, int shift) => ((color >>> shift) & 255) / 255;
  final b = (channel(dest, 16), channel(dest, 8), channel(dest, 0));
  final s = (channel(src, 16), channel(src, 8), channel(src, 0));
  final blend = switch (mode) {
    LayerBlendMode.hue => _withLum(_withSat(s, _sat(b)), _lum(b)),
    LayerBlendMode.saturation => _withLum(_withSat(b, _sat(s)), _lum(b)),
    LayerBlendMode.color => _withLum(s, _lum(b)),
    LayerBlendMode.luminosity => _withLum(b, _lum(s)),
    LayerBlendMode.add => s,
    _ => (
      _separable(b.$1, s.$1, mode),
      _separable(b.$2, s.$2, mode),
      _separable(b.$3, s.$3, mode),
    ),
  };
  int out(double back, double source, double mixed) {
    final c = plus
        ? math.min(alpha, sa * source + da * back)
        : sa * (1 - da) * source + sa * da * mixed + (1 - sa) * da * back;
    return (255 * c / alpha).round().clamp(0, 255);
  }

  return ((alpha * 255).round() << 24) |
      (out(b.$1, s.$1, blend.$1) << 16) |
      (out(b.$2, s.$2, blend.$2) << 8) |
      out(b.$3, s.$3, blend.$3);
}

/// Approximate light-emitting paint in straight RGBA on the active layer.
/// Combine lightness separately from hue so even a fully saturated primary
/// can approach white as energy builds. A lone dab retains its original RGB.
int compositeStampPixel(
  int dest,
  int src,
  double coverage,
  LayerBlendMode mode,
  bool luminance,
) {
  if (!luminance ||
      (mode != LayerBlendMode.add && mode != LayerBlendMode.screen) ||
      dest >>> 24 == 0) {
    return compositeLayerPixel(dest, src, coverage, mode);
  }
  final sa = (src >>> 24) / 255 * coverage;
  if (sa <= 0) return dest;
  final da = (dest >>> 24) / 255;
  final plus = mode == LayerBlendMode.add;
  final alpha = plus ? math.min(1.0, da + sa) : da + sa - da * sa;
  _Rgb rgb(int v) =>
      (((v >>> 16) & 255) / 255, ((v >>> 8) & 255) / 255, (v & 255) / 255);
  final b = rgb(dest), s = rgb(src);
  final back = _lum(b) * da, incoming = _lum(s) * sa;
  final target = ((back + incoming - (plus ? 0 : back * incoming)) / alpha)
      .clamp(0.0, 1.0);
  double mix(double d, double c) => (d * da + c * sa) / (da + sa);
  final result = _withLum((
    mix(b.$1, s.$1),
    mix(b.$2, s.$2),
    mix(b.$3, s.$3),
  ), target);
  int byte(double v) => (255 * v).round().clamp(0, 255);
  return byte(alpha) << 24 |
      byte(result.$1) << 16 |
      byte(result.$2) << 8 |
      byte(result.$3);
}

// Decode once per byte value. A 16-bit inverse table keeps powers out of the
// dab loop, including the linear toe of the sRGB transfer function.
double _decodeSrgb(double c) =>
    c <= .04045 ? c / 12.92 : math.pow((c + .055) / 1.055, 2.4).toDouble();

final _linear = Float64List.fromList(
  List.generate(256, (i) => _decodeSrgb(i / 255)),
);
final _encoded = _inverseSrgb();

Uint8List _inverseSrgb() {
  // Fill runs between byte rounding thresholds, avoiding 65536 powers
  // and a temporary list on first pen contact.
  final table = Uint8List(65536);
  int start = 0;
  for (int i = 0; i < 255; i++) {
    final end = (_decodeSrgb((i + .5) / 255) * 65535).ceil();
    table.fillRange(start, end, i);
    start = end;
  }
  table.fillRange(start, table.length, 255);
  return table;
}

/// Screen accumulates bounded light within a contact. Add combines that
/// contact with pre-existing pigment. Neither operation samples paper.
int compositeLinearLight(
  int dest,
  int src,
  double coverage, {
  required bool add,
}) {
  if (coverage <= 0) return dest;
  final sa = (src >>> 24) / 255 * (coverage < 1 ? coverage : 1.0);
  if (sa <= 0) return dest;
  final da = (dest >>> 24) / 255;
  if (da == 0) {
    final alpha = (sa * 255).round();
    return alpha == 0 ? 0 : alpha << 24 | (src & 0xffffff);
  }
  final alpha = add ? math.min(1.0, sa + da) : sa + da * (1 - sa);
  return (alpha * 255).round() << 24 |
      _lightChannel(dest >> 16, src >> 16, da, sa, alpha, add) << 16 |
      _lightChannel(dest >> 8, src >> 8, da, sa, alpha, add) << 8 |
      _lightChannel(dest, src, da, sa, alpha, add);
}

// No capturing closure per lit texel. Keep the division before scaling,
// including for near-opaque destinations, to preserve byte rounding.
@pragma('vm:prefer-inline')
int _lightChannel(int dest, int src, double da, double sa, double alpha, bool add) {
  final b = _linear[dest & 255] * da;
  final s = _linear[src & 255] * sa;
  final energy = add ? b + s : b + s - b * s;
  final value = alpha == 1 ? energy : energy / alpha;
  return _encoded[value >= 1 ? 65535 : (value * 65535).round()];
}
