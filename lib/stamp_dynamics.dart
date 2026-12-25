import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/painting.dart' show HSVColor;

/// Dynamic controls used by TipStroke's StampPath. Each sample gets its own seed.
class StampDynamics {
  StampDynamics(Map<String, dynamic> source) {
    for (final key in ranges.keys) {
      values[key] = (source[key] as num? ?? (key == 'count' ? 1 : 0))
          .toDouble();
    }
    wetPaint = source['wetPaint'] == true;
    randomStart = source['randomStart'] == true;
    flipX = source['flipX'] == true;
    flipY = source['flipY'] == true;
    vectorGrain = source['vectorGrain'] == true;
    pathRotation = (source['pathRotation'] as num?)?.toDouble();
    countJitter = (source['countJitter'] as num? ?? 0).toDouble();
    followDirection = source['followDirection'] as bool? ?? false;
  }
  static const ranges = <String, (String, double, double)>{
    'spacingJitter': ('Spacing jitter', 0, 1),
    'speedSpacing': ('Spacing at speed', -1, 1),
    'pressureSpacing': ('Spacing under pressure', -1, 1),
    'releaseWidth': ('Pressure release taper', 0, 1),
    'releaseAlpha': ('Pressure release fade', 0, 1),
    'rotationJitter': ('Rotation jitter', 0, 180),
    'scatter': ('Scatter', 0, 2),
    'lateralJitter': ('Lateral jitter', 0, 2),
    'linearJitter': ('Linear jitter', 0, 2),
    'sizeJitter': ('Size jitter', 0, 1),
    'opacityJitter': ('Opacity jitter', 0, 1),
    'startTaperPx': ('Start taper', 0, 500),
    'fadeOutPx': ('Fade out', 0, 2000),
    'hueJitter': ('Hue jitter', 0, 1),
    'saturationJitter': ('Saturation jitter', 0, 1),
    'lightnessJitter': ('Lightness jitter', 0, 1),
    'darknessJitter': ('Darkness jitter', 0, 1),
    'accentJitter': ('Accent per stamp', 0, 1),
    'strokeHue': ('Stroke hue', 0, 1),
    'strokeSaturation': ('Stroke saturation', 0, 1),
    'strokeLightness': ('Stroke lightness', 0, 1),
    'strokeDarkness': ('Stroke darkness', 0, 1),
    'strokeAccent': ('Stroke accent', 0, 1),
    'pressureHue': ('Pressure hue', -1, 1),
    'pressureSaturation': ('Pressure saturation', -1, 1),
    'pressureBrightness': ('Pressure brightness', -1, 1),
    'pressureAccent': ('Pressure accent', -1, 1),
    'tiltHue': ('Tilt hue', -1, 1),
    'tiltSaturation': ('Tilt saturation', -1, 1),
    'tiltBrightness': ('Tilt brightness', -1, 1),
    'tiltAccent': ('Tilt accent', -1, 1),
    'count': ('Count', 1, 8),
    'speedGrowth': ('Speed growth', 0, 1),
    'speedOpacity': ('Speed opacity', -1, 1),
    'leanOpacity': ('Tilt opacity', -1, 1),
    'leanGradation': ('Tilt gradation', 0, 1),
    'inverseSize': ('Inverse pressure size', 0, 1),
    'inverseOpacity': ('Inverse pressure opacity', 0, 1),
    'taperWidth': ('Taper width response', 0, 1),
    'taperAlpha': ('Taper opacity response', 0, 1),
    'entryLength': ('Entry length in diameters', 0, 10),
    'wetVariation': ('Wetness jitter', 0, 1),
    'dilution': ('Dilution', 0, 1),
    'charge': ('Charge', 0, 1),
    'attack': ('Attack', 0, 1),
    'pull': ('Pigment pickup', 0, 1),
    'grade': ('Pigment grade', -1, 1),
    'wetEdge': ('Wet edge', 0, 1),
    'burnEdge': ('Burnt edge', 0, 1),
    'grainSlip': ('Texture slip', 0, 1),
    'grainZoom': ('Texture size tracking', 0, 1),
    'grainTurn': ('Texture direction', -1, 1),
    'grainOffset': ('Texture offset jitter', 0, 1),
    'grainContrast': ('Texture contrast', -1, 1),
    'grainBrightness': ('Texture brightness', -1, 1),
    'grainVariation': ('Texture depth jitter', 0, 1),
    'grainFloor': ('Minimum texture depth', 0, 1),
  };
  static const colorInputs = {
    'accentJitter',
    'strokeHue',
    'strokeSaturation',
    'strokeLightness',
    'strokeDarkness',
    'strokeAccent',
    'pressureHue',
    'pressureSaturation',
    'pressureBrightness',
    'pressureAccent',
    'tiltHue',
    'tiltSaturation',
    'tiltBrightness',
    'tiltAccent',
  };
  static const grainInputs = {
    'grainSlip',
    'grainZoom',
    'grainTurn',
    'grainOffset',
    'grainContrast',
    'grainBrightness',
    'grainVariation',
    'grainFloor',
  };
  static const wetInputs = {
    'dilution',
    'charge',
    'attack',
    'pull',
    'grade',
    'wetVariation',
    'wetEdge',
    'burnEdge',
  };
  static const optional = {
    ...wetInputs,
    'spacingJitter',
    'speedSpacing',
    'pressureSpacing',
    'releaseWidth',
    'releaseAlpha',
    'speedGrowth',
    'speedOpacity',
    'leanOpacity',
    'leanGradation',
    'inverseSize',
    'inverseOpacity',
    'taperWidth',
    'taperAlpha',
    'entryLength',
    ...grainInputs,
    ...colorInputs,
    'lightnessJitter',
    'darknessJitter',
    'lateralJitter',
    'linearJitter',
  };
  final values = <String, double>{};
  late bool wetPaint, followDirection, randomStart, flipX, flipY, vectorGrain;
  double? pathRotation;
  late double countJitter;
  static const flags = [
    'wetPaint',
    'randomStart',
    'flipX',
    'flipY',
    'vectorGrain',
  ];
  static const transforms = [...flags, 'pathRotation', 'countJitter'];

  // Resolve the ±pi seam before applying a fractional rotation.
  double unwrap(double bearing, double? previous) {
    if (!followDirection ||
        pathRotation == null ||
        previous == null ||
        pathRotation!.abs() == 1)
      return bearing;
    return bearing +
        ((previous - bearing) / (2 * math.pi)).round() * 2 * math.pi;
  }

  int impressions(int mark, int stroke) {
    final max = value('count').round();
    if (countJitter == 0 || max == 1) return max;
    final min = (max * (1 - countJitter)).round().clamp(1, max);
    return min +
        (noise(mark ^ stroke, 60) * (max - min + 1)).floor().clamp(
          0,
          max - min,
        );
  }

  int reflection(int mark, int stroke) =>
      (flipX && noise(mark ^ stroke, 61) < .5 ? 1 : 0) |
      (flipY && noise(mark ^ stroke, 62) < .5 ? 2 : 0);

  Map<String, dynamic> get package => {
    for (final e in values.entries)
      if (e.value != 0 || !optional.contains(e.key)) e.key: e.value,
    'count': values['count']!.toInt(),
    'followDirection': followDirection,
    if (wetPaint) 'wetPaint': true,
    if (randomStart) 'randomStart': true,
    if (flipX) 'flipX': true,
    if (flipY) 'flipY': true,
    if (vectorGrain) 'vectorGrain': true,
    if (pathRotation != null) 'pathRotation': pathRotation,
    if (countJitter > 0) 'countJitter': countJitter,
  };
  double value(String key) => values[key]!;
  // One interval per path mark, shared by all impressions in its count.
  double interval(int seed, int mark, double pressure, double speed) {
    final jitter = value('spacingJitter');
    final shift = jitter == 0 ? 0.0 : jitter * (2 * noise(seed + mark, 57) - 1);
    return (1 +
            shift +
            value('speedSpacing') * (speed / 2500).clamp(0, 1) +
            value('pressureSpacing') * pressure.clamp(0, 1))
        .clamp(.1, 4.0);
  }

  static double noise(int seed, int channel) {
    int n = (seed * 374761393 + channel * 668265263).toUnsigned(32);
    n = ((n ^ (n >>> 13)) * 1274126177).toUnsigned(32);
    return ((n ^ (n >>> 16)) >>> 8) / 16777215;
  }

  ({Offset offset, double angle, double size, double opacity, int color}) dab(
    int seed,
    double size,
    double distance,
    double bearing,
    int color, {
    double speed = 0,
    int strokeSeed = 0,
    double? continuousBearing,
    bool mask = false,
    double pressure = 0,
    double release = 0,
    double tilt = 0,
    int accent = 0xffffd590,
  }) {
    final start = value('startTaperPx'), fade = value('fadeOutPx');
    final taper = start > 0 ? (distance / start).clamp(.02, 1) : 1;
    final radius = size * value('scatter') * math.sqrt(noise(seed, 2));
    final theta = noise(seed, 3) * 2 * math.pi;
    // Keep the gesture channels constant across all stamps, including
    // multiple impressions emitted for a single input sample.
    final p = pressure.clamp(0.0, 1.0);
    final velocity = (speed / 2500).clamp(0.0, 1.0);
    final entry = value('entryLength') * size;
    final startWeight = entry == 0
        ? 0.0
        : 1 - (distance / entry).clamp(.02, 1.0);
    double modulation(double v, double amount) =>
        1 - v.abs() * (v < 0 ? amount : 1 - amount);
    final t = (tilt / (math.pi / 2)).clamp(0.0, 1.0);
    double response(String property, double amount) {
      final depth = value(property);
      return depth < 0 ? -depth * (1 - amount) : depth * amount;
    }

    final secondary =
        (value('accentJitter') * noise(seed, 12) +
                value('strokeAccent') * noise(strokeSeed, 13) +
                response('pressureAccent', p) +
                response('tiltAccent', t))
            .clamp(0.0, 1.0);
    if (secondary > 0) {
      color = Color.lerp(
        Color(color),
        Color(accent).withAlpha(color >>> 24),
        secondary,
      )!.toARGB32();
    }
    final turn =
        value('strokeHue') * (noise(strokeSeed, 14) - .5) +
        value('pressureHue') * p +
        value('tiltHue') * t;
    final saturation =
        value('strokeSaturation') * (2 * noise(strokeSeed, 15) - 1);
    if (turn != 0 ||
        saturation != 0 ||
        value('pressureSaturation') != 0 ||
        value('tiltSaturation') != 0) {
      final hsv = HSVColor.fromColor(Color(color));
      double sat = (hsv.saturation + saturation).clamp(0.0, 1.0);
      for (final (k, x) in [('pressureSaturation', p), ('tiltSaturation', t)]) {
        final depth = value(k);
        sat += depth.abs() * ((depth < 0 ? 1 - x : x) - sat);
      }
      color = hsv
          .withHue((hsv.hue + 360 * turn) % 360)
          .withSaturation(sat.clamp(0.0, 1.0))
          .toColor()
          .toARGB32();
    }
    if (value('hueJitter') != 0 || value('saturationJitter') != 0) {
      final hsv = HSVColor.fromColor(Color(color));
      final hue =
          (hsv.hue + (noise(seed, 6) * 2 - 1) * value('hueJitter') * 180) % 360;
      color = hsv
          .withHue(hue)
          .withSaturation(
            (hsv.saturation +
                    (noise(seed, 7) * 2 - 1) * value('saturationJitter'))
                .clamp(0, 1),
          )
          .toColor()
          .toARGB32();
    }
    final tone =
        value('strokeLightness') * noise(strokeSeed, 16) -
        value('strokeDarkness') * noise(strokeSeed, 17) +
        value('pressureBrightness') * (1 - 2 * p) +
        value('tiltBrightness') * (1 - 2 * t);
    if (tone != 0 ||
        value('lightnessJitter') != 0 ||
        value('darknessJitter') != 0) {
      final shift =
          (tone +
                  noise(seed, 10) * value('lightnessJitter') -
                  noise(seed, 11) * value('darknessJitter'))
              .clamp(-1.0, 1.0);
      int channel(int bits) {
        final v = (color >>> bits) & 255;
        return (v + (shift > 0 ? 255 - v : v) * shift).round();
      }

      color =
          (color & 0xff000000) |
          (channel(16) << 16) |
          (channel(8) << 8) |
          channel(0);
    }
    var offset = Offset(math.cos(theta) * radius, math.sin(theta) * radius);
    if (value('lateralJitter') != 0 || value('linearJitter') != 0) {
      final across = size * value('lateralJitter') * (noise(seed, 8) - .5);
      final along = size * value('linearJitter') * (noise(seed, 9) - .5);
      final cs = math.cos(bearing), sn = math.sin(bearing);
      offset += Offset(along * cs - across * sn, along * sn + across * cs);
    }
    return (
      offset: offset,
      angle:
          (followDirection
              ? (continuousBearing ?? bearing) * (pathRotation ?? 1)
              : 0) +
          (randomStart ? 2 * math.pi * noise(strokeSeed, mask ? 64 : 63) : 0) +
          (noise(seed, 4) * 2 - 1) * value('rotationJitter') * math.pi / 180,
      size:
          taper *
          (1 - release * value('releaseWidth')) *
          (1 + velocity * value('speedGrowth')) *
          (1 - startWeight * value('taperWidth')) *
          (1 - .99 * p * value('inverseSize')) *
          (1 - value('sizeJitter') * noise(seed, 1)),
      opacity:
          (1 - release * value('releaseAlpha')) *
          modulation(value('speedOpacity') * .85, velocity) *
          modulation(value('leanOpacity') * .85, t) *
          (1 - startWeight * value('taperAlpha')) *
          (1 - .99 * p * value('inverseOpacity')) *
          (fade > 0 ? (1 - distance / fade).clamp(0, 1) : 1) *
          (1 - value('opacityJitter') * noise(seed, 5)),
      color: color,
    );
  }
}
