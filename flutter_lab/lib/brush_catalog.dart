import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Serialized by the native Kotlin BrushPackage encoder, including stamp texture bytes.
class LibraryBrush {
  LibraryBrush._(this.source) {
    final stamp = source['stamp'] as Map<String, dynamic>? ?? {};
    final ink = source['ink'] as Map<String, dynamic>? ?? {};
    final texture = stamp['grainTexture'] as Map<String, dynamic>?;
    if (texture != null) {
      mask = base64Decode(texture['coverage'] as String);
      maskWidth = texture['width'] as int;
      maskHeight = texture['height'] as int;
    }
    angle =
        ((stamp['rotationDegrees'] ?? ink['rotationDegrees'] ?? 0) as num) *
        math.pi /
        180;
    aspect = ((stamp['aspectRatio'] ?? ink['aspectRatio'] ?? 1) as num)
        .toDouble();
    flow = ((stamp['flow'] ?? ink['flow'] ?? 1) as num).toDouble();
    tiltSize = ((ink['tiltSize'] ?? 0) as num).toDouble();
    graphite = ink['texture'] == 'GRAPHITE';
    soft = ink['texture'] == 'SOFT' || source['engine'] == 'AIRBRUSH';
    pencil = source['engine'] == 'PENCIL';
    reset();
  }
  final Map<String, dynamic> source;
  String get id => source['id'] as String;
  String get name => source['name'] as String;
  bool get usesInkMesh => source['ink'] != null;
  late final bool pencil, graphite, soft;
  late final double angle, aspect, flow, tiltSize;
  Uint8List? mask;
  int maskWidth = 0, maskHeight = 0;
  double size = 10,
      opacity = 1,
      hardness = 1,
      spacing = .1,
      stabilization = 0,
      minWidth = 1,
      minOpacity = 1,
      widthExponent = 1,
      opacityExponent = 1,
      speedTaper = 0,
      shadeSize = 1,
      shadeOpacity = .62;
  bool gradualTilt = false;
  double get shadeStart => number('shadeStart');
  double get shadeTransition => number('shadeTransition');
  double number(String name) => (source[name] as num).toDouble();
  void reset() {
    size = number('size');
    opacity = number('opacity');
    hardness = number('hardness');
    spacing = number('spacing');
    stabilization = number('stabilization');
    minWidth = number('pressureSizeStart');
    minOpacity = number('pressureOpacityStart');
    widthExponent = number('pressureSizeExponent');
    opacityExponent = number('pressureOpacityExponent');
    speedTaper = number('speedTaper');
    shadeSize = number('shadeSize');
    shadeOpacity = number('shadeOpacity');
    gradualTilt = source['tiltMode'] == 'GRADUAL';
  }

  Map<String, dynamic> preferences() => {
    'size': size,
    'opacity': opacity,
    'hardness': hardness,
    'spacing': spacing,
    'stabilization': stabilization,
    'minWidth': minWidth,
    'minOpacity': minOpacity,
    'speedTaper': speedTaper,
    'shadeSize': shadeSize,
    'shadeOpacity': shadeOpacity,
    'gradualTilt': gradualTilt,
  };
  void restore(Map<String, dynamic> prefs) {
    double value(String key, double fallback, double low, double high) {
      final input = prefs[key];
      return input is num && input.isFinite
          ? input.toDouble().clamp(low, high)
          : fallback;
    }

    size = value('size', size, 2, 512);
    hardness = value('hardness', hardness, 0, 1);
    opacity = value('opacity', opacity, .05, 1);
    spacing = value('spacing', spacing, .001, 2);
    stabilization = value('stabilization', stabilization, 0, 1);
    minWidth = value('minWidth', minWidth, .01, 1);
    minOpacity = value('minOpacity', minOpacity, .01, 1);
    speedTaper = value('speedTaper', speedTaper, 0, 1);
    shadeSize = value('shadeSize', shadeSize, 0, 4);
    shadeOpacity = value('shadeOpacity', shadeOpacity, .2, 1);
    if (prefs['gradualTilt'] is bool)
      gradualTilt = prefs['gradualTilt'] as bool;
  }

  double widthAt(double pressure) =>
      minWidth + (1 - minWidth) * math.pow(pressure.clamp(0, 1), widthExponent);
  double opacityAt(double pressure) =>
      opacity *
      (minOpacity +
          (1 - minOpacity) * math.pow(pressure.clamp(0, 1), opacityExponent));
  double shadeAt(double tilt) {
    if (gradualTilt) {
      final full = 1.2 - (1.2 - .08) * number('tiltSensitivity');
      final t = ((tilt - .02) / (full - .02)).clamp(0.0, 1.0);
      return 1 - math.pow(1 - t, 3).toDouble();
    }
    final t = ((tilt - shadeStart) / shadeTransition).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  double textureAt(int x, int y) {
    final texture = mask;
    return texture == null
        ? 1
        : texture[(y % maskHeight) * maskWidth + x % maskWidth] / 255;
  }

  static List<LibraryBrush> parse(String json) => (jsonDecode(json) as List)
      .cast<Map<String, dynamic>>()
      .map(LibraryBrush._)
      .toList();
}
