import 'tip_studio_settings.dart';
import 'native_graphite_grain.g.dart';
import 'plume.dart';
import 'glass_finish.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'stamp_dynamics.dart';
import 'layer_blend.dart';
import 'mask_modes.dart';
export 'mask_modes.dart';

const stampBlends = {
  LayerBlendMode.normal: 'Normal',
  LayerBlendMode.multiply: 'Multiply',
  LayerBlendMode.screen: 'Screen',
  LayerBlendMode.add: 'Add',
  LayerBlendMode.lighten: 'Lighten',
};

class _TextureCoverage {
  _TextureCoverage.fromBytes(Uint8List bytes)
    : pixels = Uint8List.fromList(bytes).asUnmodifiableView();
  _TextureCoverage.fromText(String text)
    : pixels = base64Decode(text).asUnmodifiableView() {
    _text = text;
  }

  final Uint8List pixels;
  String? _text;
  String get encoded => _text ??= base64Encode(pixels);
}

/// The mark a tip makes. Package versions are only used for interchange.
enum TipStyle {
  pixel('Pixel', 'Draw freehand, pull straight lines or dither on the pixel grid.'),
  line('Solid line', 'Draw a smooth, continuous line that responds to pressure.'),
  ink('Ink', 'Adjust nib shape, ink texture and how overlapping marks build up.'),
  stamp('Shape & grain', 'Paint with a texture, custom image or scattered marks.'),
  pencil('Pencil', 'Tilt from a fine point to broad graphite shading.'),
  fur('Fur', 'Stroke in the direction of the coat. Layer short strokes for depth.'),
  fire('Fire', 'Draw the base of a flame. Pressure controls its height.'),
  soap('Soap bubble', 'Tap for a bubble. Drag to stretch it, press to inflate it.'),
  bubble('Bubble outline', 'Trace the perimeter. Lift to join the ends and shade the inside.'),
  glass('Liquid glass', 'Tap for a sphere or drag to stretch one glossy ribbon.'),
  airbrush('Airbrush', 'Shade with a soft edge and even coverage.');

  const TipStyle(this.label, this.hint);
  final String label, hint;
}

/// Serialized by the native Kotlin BrushPackage encoder, including stamp texture bytes.
class LibraryBrush {
  LibraryBrush._(this.source) {
    reset();
  }
  // Keep the active mark separate from the reset preset. Old packages and
  // new tips enter the same painter with the same resolved properties.
  static const pixelModes = ['pencil', 'line', 'dither'];
  String? _pixelMode;
  String? get pixelMode => _pixelMode;
  late TipStyle _style;
  TipStyle get style => _style;
  late String _engine;
  late int _version;
  late Map<String, dynamic> _options;

  static const previewModes = ['Auto', 'Stroke', 'Stamp'];
  String previewMode = 'Auto';
  double? previewSize;
  bool get stampPreview => supportsTexture && (previewMode == 'Stamp' ||
      previewMode == 'Auto' && usesStamps && spacing >= 1);
  LibraryBrush? secondary;
  static const transfers=['Standard','Light glaze','Uniform glaze','Intense glaze','Heavy glaze','Uniform blending','Intense blending'];
  String transfer='Standard';
  bool get maxTransfer=>usesStamps&&(transfer=='Light glaze'||transfer=='Uniform glaze');
  bool get recursiveTransfer=>usesStamps&&(transfer=='Uniform blending'||transfer=='Intense blending');
  int combineMode=1,grainMode=1;
  bool independentMask=false;
  GlassFinish? finish;
  Plume? plume;

  void _setTip(Map<String, dynamic> data) {
    previewMode = previewModes.contains(data['previewMode'])
        ? data['previewMode'] as String : 'Auto';
    final preview = data['previewSize'];
    previewSize = preview is num && preview.isFinite
        ? preview.toDouble().clamp(0, 1) : null;
    studio = TipStudioSettings.read(data['studio']);
    _engine = data['engine'] as String;
    _version = data['version'] as int;
    _pixelMode = pixelModes.contains(data['pixelMode']) ? data['pixelMode'] as String : null;
    plume = data['plume'] == null ? null : Plume.read(data['plume']);
    _style = plume != null ? (plume!.fire ? TipStyle.fire : TipStyle.fur)
        : _pixelMode != null ? TipStyle.pixel
        : data['stamp'] != null ? TipStyle.stamp
        : data['ink'] != null ? TipStyle.ink
        : data['bubble'] == 'soap' ? TipStyle.soap
        : data['bubble'] == 'ribbon' ? TipStyle.glass
        : data['bubble'] == true ? TipStyle.bubble
        : _engine == 'PENCIL' ? TipStyle.pencil
        : _engine == 'AIRBRUSH' ? TipStyle.airbrush : TipStyle.line;
    finish = style == TipStyle.glass && data['material'] is Map
        ? GlassFinish.read(data['material']) : null;
    _grainCoverage = null;
    _shapeCoverage = null;
    final stamp = data['stamp'] as Map<String, dynamic>? ?? {};
    final ink = data['ink'] as Map<String, dynamic>? ?? {};
    _options = style == TipStyle.stamp ? stamp : ink;
    inkTexture = ink['texture'] as String? ?? 'SOLID';
    inkRounding = (ink['rounding'] as num? ?? 1).toDouble();
    // Older Ink packages require particles for the Gaussian texture. A
    // separate placement choice lets current readers paint it continuously.
    separateStamps = canSeparateStamps &&
        (data['separateStamps'] is bool
            ? data['separateStamps'] as bool
            : style == TipStyle.stamp || ink['particles'] == true);
    inkBuildup = ink['accumulate'] == true;
    if (stamp['shapeTexture'] case final Map<String, dynamic> shape) {
      _shapeCoverage = _TextureCoverage.fromText(shape['coverage'] as String);
      shapeWidth = shape['width'] as int;
      shapeHeight = shape['height'] as int;
    }
    if(stamp['transfer']!=null&&!transfers.contains(stamp['transfer']))throw const FormatException('Unknown stamp transfer.');
    transfer=stamp['transfer']??'Standard';
    final child=stamp['secondary'];
    if(child!=null && (child is! Map<String,dynamic> || child['stamp'] is! Map || child['stamp']['secondary']!=null)){
      throw const FormatException('Expected a single secondary stamp.');
    }
    secondary=child==null?null:LibraryBrush.fromPackage(child);
    if(secondary!=null && (secondary!.style!=TipStyle.stamp||!secondary!.usesStamps)){
      throw const FormatException('Expected a secondary stamp.');
    }
    if(stamp['grainMode']!=null&&stamp['grainMode'] is! int||stamp['combineMode']!=null&&stamp['combineMode'] is! int)throw const FormatException('Expected integer mask modes.');
    grainMode=stamp['grainMode']??1;
    if(!maskModes.containsKey(grainMode))throw const FormatException('Invalid grain mode.');
    if(stamp.containsKey('independentMask')&&stamp['independentMask'] is! bool)throw const FormatException('Invalid mask spacing.');
    independentMask=stamp['independentMask']==true;
    combineMode=stamp['combineMode']??1;
    if(!maskModes.containsKey(combineMode))throw const FormatException('Invalid combine mode.');
    stampBlend = LayerBlendMode.fromStorage(stamp['paintBlend'] as String? ?? 'NORMAL');
    linearEmission = stamp['linearEmission'] == true;
    luminanceBlend = stamp['luminanceBlend'] == true;
    smoothShape = stamp['smoothShape'] == true;
    smoothGrain = stamp['smoothGrain'] == true;
    dynamics = data['stamp'] == null ? null : StampDynamics(stamp);
    shape = stamp['shape'] as String? ?? 'ROUND';
    final textureSettings = data['texture'] as Map<String, dynamic>? ?? stamp;
    applyTexture(textureSettings);
    angle =
        ((stamp['rotationDegrees'] ?? ink['rotationDegrees'] ?? 0) as num) *
        math.pi /
        180;
    aspect = ((stamp['aspectRatio'] ?? ink['aspectRatio'] ?? 1) as num)
        .toDouble();
    flow = ((stamp['flow'] ?? ink['flow'] ?? 1) as num).toDouble();
    tiltSize = ((stamp['tiltSize'] ?? ink['tiltSize'] ?? 0) as num).toDouble();
  }

  void applyTexture(Map<String, dynamic> textureSettings) {
    _grainCoverage = null;
    grainType = textureSettings['grain'] as String? ?? 'NONE';
    grainScale = (textureSettings['grainScale'] as num? ?? 64).toDouble();
    grainDepth = (textureSettings['grainDepth'] as num? ?? 1).toDouble();
    texturePosition = TexturePosition.read(textureSettings['grainPlacement']);
    final texture = textureSettings['grainTexture'] as Map<String, dynamic>?;
    if (texture != null) {
      _grainCoverage = _TextureCoverage.fromText(texture['coverage'] as String);
      maskWidth = texture['width'] as int;
      maskHeight = texture['height'] as int;
    }
  }

  factory LibraryBrush.fromPackage(Map<String, dynamic> source) {
    String string(String key, int length, {bool required = true}) {
      final value = source[key];
      if (value is! String ||
          value.length > length ||
          required && value.trim().isEmpty)
        throw FormatException('Invalid tip $key.');
      return value;
    }

    void check(Map<String, dynamic> data, String key, double min, double max) {
      final value = data[key];
      if (value is! num || !value.isFinite || value < min || value > max)
        throw FormatException('Invalid tip $key.');
    }

    if (source['format'] != 'tipstroke-brush' ||
        ![1, 2, 3].contains(source['version']) ||
        ![1, 2, 3, 4].contains(source['schemaVersion']) ||
        !['PENCIL', 'INK', 'AIRBRUSH'].contains(source['engine']))
      throw const FormatException('Unsupported tip format.');
    if (source.containsKey('previewMode') && !previewModes.contains(source['previewMode'])) {
      throw const FormatException('Unknown tip preview mode.');
    }
    if (source.containsKey('previewSize')) check(source, 'previewSize', 0, 1);
    string('id', 100);
    string('name', 60);
    string('author', 80, required: false);
    string('description', 1000, required: false);
    for (final (key, min, max) in <(String, double, double)>[
      ('size', 1, 65536),
      ('opacity', .05, 1),
      ('hardness', 0, 1),
      ('spacing', .001, 2),
      ('stabilization', 0, 1),
      ('pressureSizeStart', .01, 1),
      ('pressureOpacityStart', .01, 1),
      ('pressureOpacityEnd', 1, 1),
      ('pressureSizeEnd', 1, 1),
      ('pressureSizeExponent', .25, 2),
      ('pressureOpacityExponent', .25, 2),
      ('speedTaper', 0, 1),
      ('pointSize', .5, 2),
      ('tiltSensitivity', 0, 1),
      ('shadeSize', 0, 4),
      ('shadeOpacity', .2, 1),
      ('grain', 0, 1),
      ('shadeStart', .0799, 1.1001),
      ('shadeTransition', .0349, 1.121),
    ]) {
      check(source, key, min, max);
    }
    if (source.containsKey('separateStamps') && source['separateStamps'] is! bool) {
      throw const FormatException('Invalid stamp placement.');
    }
    final stamp = source['stamp'], ink = source['ink'];
    if (source['plume'] != null && (stamp != null || ink != null ||
        source['pixelMode'] != null || source['bubble'] != null || source['engine'] != 'INK')) {
      throw const FormatException('Conflicting plume controls.');
    }
    if (source['pixelMode'] != null &&
        (!pixelModes.contains(source['pixelMode']) || stamp != null || ink != null ||
            source['bubble'] != null || source['engine'] != 'INK')) {
      throw const FormatException('Invalid pixel tip.');
    }
    if (source['bubble'] != null && (stamp != null || ink != null || source['engine'] != 'INK')) {
      throw const FormatException('Bubble tips use a continuous round stroke.');
    }
    if (stamp != null && ink != null ||
        (ink != null) != (source['version'] == 3))
      throw const FormatException('Conflicting tip engines.');
    final surface = source['texture'];
    if (surface != null &&
        (stamp != null || surface is! Map<String, dynamic>)) {
      throw const FormatException('Conflicting texture sources.');
    }
    for (final tip in [stamp, ink, surface]) {
      if (tip == null) continue;
      if (tip is! Map<String, dynamic>)
        throw const FormatException('Invalid tip source.');
      if (tip != surface)
        for (final (key, min, max) in <(String, double, double)>[
          ('aspectRatio', .1, 1),
          ('rotationDegrees', -180, 180),
          ('flow', .01, 1),
          ('tiltSize', 0, 3),
        ]) {
          check(tip, key, min, max);
        }
      if (tip == ink) {
        check(tip, 'rounding', 0, 1);
        if (!['SOLID', 'GRAPHITE', 'SOFT'].contains(tip['texture']) ||
            tip['particles'] is! bool ||
            tip['accumulate'] is! bool ||
            (tip['texture'] == 'SOFT' && tip['particles'] != true)) {
          throw const FormatException('Invalid Ink controls.');
        }
      }
      if (tip == stamp || tip == surface) {
        for (final key in ['shapeTexture', 'grainTexture']) {
          if (tip[key] == null) continue;
          final texture = tip[key];
          if (texture is! Map ||
              texture['width'] is! int ||
              texture['height'] is! int ||
              texture['coverage'] is! String)
            throw const FormatException('Invalid tip texture.');
          final w = texture['width'] as int, h = texture['height'] as int;
          if (w < 1 ||
              w > 256 ||
              h < 1 ||
              h > 256 ||
              base64Decode(texture['coverage'] as String).length != w * h)
            throw const FormatException(
              'Tip texture must be 1–256 px per side.',
            );
        }
        if (tip == surface) {
          if (![
                'NONE',
                'PAPER',
                'NOISE',
                'LINES',
                'IMAGE',
                'GRAPHITE',
              ].contains(tip['grain']) ||
              tip['grain'] == 'IMAGE' && tip['grainTexture'] == null) {
            throw const FormatException('Missing texture.');
          }
          check(tip, 'grainDepth', 0, 1);
          check(tip, 'grainScale', 2, 512);
          continue;
        }
        if (![
              'ROUND',
              'SQUARE',
              'OVAL',
              'BRISTLES',
              'IMAGE',
            ].contains(stamp['shape']) ||
            ![
              'NONE',
              'PAPER',
              'NOISE',
              'GRAPHITE',
              'LINES',
              'IMAGE',
            ].contains(stamp['grain']) ||
            stamp['shape'] == 'IMAGE' && stamp['shapeTexture'] == null ||
            stamp['grain'] == 'IMAGE' && stamp['grainTexture'] == null)
          throw const FormatException('Missing tip shape or grain.');
        for (final e in StampDynamics.ranges.entries) {
          if (StampDynamics.optional.contains(e.key) && !tip.containsKey(e.key)) continue;
          check(tip, e.key, e.value.$2, e.value.$3);
        }
        if (tip.containsKey('paintBlend') &&
            !stampBlends.keys.any((mode) => mode.storage == tip['paintBlend'])) {
          throw const FormatException('Unknown stamp blend.');
        }
        for (final key in ['smoothShape', 'smoothGrain', 'luminanceBlend', 'linearEmission', ...StampDynamics.flags]) {
          if (tip.containsKey(key) && tip[key] is! bool) {
            throw const FormatException('Invalid mask filtering.');
          }
        }
        if (tip.containsKey('pathRotation')) check(tip, 'pathRotation', -1, 1);
        if (tip.containsKey('countJitter')) check(tip, 'countJitter', 0, 1);
        if (tip['count'] is! int || tip['followDirection'] is! bool)
          throw const FormatException('Invalid stamp controls.');
        check(tip, 'grainDepth', 0, 1);
        check(tip, 'grainScale', 2, 512);
      }
    }
    return LibraryBrush._(
      Map.of(source)
        ..remove('ownsDefault')
        ..remove('resetPreset'),
    );
  }

  Map<String, dynamic> get textureFields => {
    'grain': grainType,
    'grainDepth': grainDepth,
    'grainScale': grainScale,
    'grainPlacement': texturePosition.code,
    if (mask != null)
      'grainTexture': {
        'width': maskWidth,
        'height': maskHeight,
        'coverage': _grainCoverage!.encoded,
      },
  };
  late TipStudioSettings studio;
  Map<String, dynamic> get _studioFields => {
    if (previewMode != 'Auto') 'previewMode': previewMode,
    if (previewSize != null) 'previewSize': previewSize,
    if (studio.fields.isNotEmpty) 'studio': studio.fields,
    if (style != TipStyle.stamp &&
        (grainType != 'NONE' ||
            mask != null ||
            texturePosition != TexturePosition.canvas ||
            grainDepth != 1 ||
            grainScale != 64))
      'texture': textureFields,
  };

  Map<String, dynamic> package() => {
    ...(Map.of(source)
      ..remove('stamp')
      ..remove('ink')
      ..remove('bubble')
      ..remove('material')
      ..remove('pixelMode')
      ..remove('plume')
      ..remove('separateStamps')
      ..remove('previewMode')
      ..remove('previewSize')
      ..remove('studio')
      ..remove('texture')),
    'version': _version,
    'engine': _engine,
    if (pixelMode != null) 'pixelMode': pixelMode,
    ..._placementFields,
    ..._studioFields,
    if (style == TipStyle.soap) 'bubble': 'soap',
    if (style == TipStyle.bubble) 'bubble': true,
    if (style == TipStyle.glass) 'bubble': 'ribbon',
    if (plume != null) 'plume': plume!.fields,
    if (finish != null) 'material': finish!.fields,
    if (style == TipStyle.stamp)
      'stamp': {
        ...(Map.of(_options)
          ..remove('secondary')
          ..remove('combineMode')
          ..remove('independentMask')
          ..remove('grainMode')
          ..remove('transfer')
          ..remove('grainTexture')
          ..removeWhere((key, _) => StampDynamics.optional.contains(key) || StampDynamics.transforms.contains(key))
          ..remove('paintBlend')
          ..remove('linearEmission')
          ..remove('luminanceBlend')
          ..remove('smoothShape')
          ..remove('smoothGrain')
          ..remove('shapeTexture')),
        if(transfer!='Standard')'transfer':transfer,
        if(grainMode!=1)'grainMode':grainMode,
        if(secondary!=null&&independentMask)'independentMask':true,
        if(secondary!=null)...{'secondary':secondary!.package(),'combineMode':combineMode},
        if (stampBlend != LayerBlendMode.normal) 'paintBlend': stampBlend.storage,
        if (linearEmission) 'linearEmission': true,
        if (luminanceBlend) 'luminanceBlend': true,
        if (smoothShape) 'smoothShape': true,
        if (smoothGrain) 'smoothGrain': true,
        ..._tipValues,
        ...dynamics!.package,
        'shape': shape,
        ...textureFields,
        if (shapePixels != null)
          'shapeTexture': {
            'width': shapeWidth,
            'height': shapeHeight,
            'coverage': _shapeCoverage!.encoded,
          },
      },
    if (style == TipStyle.ink)
      'ink': {
        ..._options,
        ..._tipValues,
        'texture': inkTexture,
        'rounding': inkRounding,
        'particles': separateStamps || inkTexture == 'SOFT',
        'accumulate': inkBuildup,
      },
    'size': size,
    'opacity': opacity,
    'hardness': hardness,
    'spacing': spacing,
    'stabilization': stabilization,
    'pressureSizeStart': minWidth,
    'pressureSizeExponent': widthExponent,
    'pressureOpacityStart': minOpacity,
    'pressureOpacityExponent': opacityExponent,
    'speedTaper': speedTaper,
    'shadeSize': shadeSize,
    'pointSize': pointSize,
    'grain': pencilGrain,
    'shadeOpacity': shadeOpacity,
    'shadeStart': shadeStart,
    'shadeTransition': shadeTransition,
    'tiltSensitivity': tiltSensitivity,
    'tiltMode': gradualTilt ? 'GRADUAL' : 'SHADING_SWITCH',
  };
  Map<String, dynamic> get _tipValues => {
    'rotationDegrees': angle * 180 / math.pi,
    'aspectRatio': aspect,
    'flow': flow,
    'tiltSize': tiltSize,
  };
  final Map<String, dynamic> source;
  String get id => source['id'] as String;
  String get name => source['name'] as String;
  bool get configurableInk => style == TipStyle.ink;
  bool get pencil => _engine == 'PENCIL';
  late String inkTexture;
  late double inkRounding;
  late bool separateStamps, inkBuildup;
  bool get canSeparateStamps =>
      style == TipStyle.stamp ||
      configurableInk ||
      pencil ||
      style == TipStyle.line ||
      style == TipStyle.airbrush;

  Map<String, bool> get _placementFields => {
    // All other custom nibs can use the existing Ink particle flag.
    if (configurableInk && inkTexture == 'SOFT' && !separateStamps)
      'separateStamps': false,
    if (style == TipStyle.stamp && !separateStamps) 'separateStamps': false,
    if (style != TipStyle.stamp && !configurableInk && separateStamps)
      'separateStamps': true,
  };

  bool get singleCoverageTip =>
      !configurableInk && dynamics == null && (soft || pencil);
  bool get buildsUpInk => configurableInk && inkBuildup;
  bool get usesStamps => separateStamps;
  bool get sweepsRoundTip =>
      !usesStamps &&
      (style == TipStyle.airbrush ||
          style == TipStyle.line ||
          style == TipStyle.stamp && shape == 'ROUND' && aspect == 1 ||
          configurableInk &&
              !buildsUpInk &&
              !graphite &&
              aspect == 1 &&
              inkRounding == 1);
  bool get glassStroke =>
      style == TipStyle.soap ||
      style == TipStyle.bubble ||
      style == TipStyle.glass;
  bool get evenPaint => supportsTexture && !studio.buildUp;
  bool get singleCoveragePaint =>
      maxTransfer ||
      evenPaint ||
      glassStroke ||
      singleCoverageTip ||
      style == TipStyle.stamp && !separateStamps ||
      style == TipStyle.line && !separateStamps ||
      configurableInk && !buildsUpInk;
  double get edgeHardness => inkTexture == 'SOFT'
      ? .04
      : soft || dynamics != null || configurableInk || style == TipStyle.line
      ? hardness
      : 1.0;

  double continuousSpacing(
    double diameter,
    double pressure, {
    double speed = 0,
  }) {
    final taper = widthAtSpeed(speed, diameter);
    if (configurableInk || style == TipStyle.stamp && !separateStamps) {
      // Bound the step by the contact's narrow axis even at full taper.
      return diameter * aspect * (soft ? .06 : .15) * widthAt(pressure) * taper;
    }
    final step = diameter * spacing;
    if (!pencil) return step;
    final pointWidth = diameter * .18 * pointSize * widthAt(pressure);
    return math.min(step, pointWidth * .5 * taper);
  }

  bool get graphite => inkTexture == 'GRAPHITE';
  bool get soft => inkTexture == 'SOFT' || _engine == 'AIRBRUSH';
  late double angle, aspect, flow, tiltSize;
  _TextureCoverage? _grainCoverage, _shapeCoverage;
  Uint8List? get mask => _grainCoverage?.pixels;
  Uint8List? get shapePixels => _shapeCoverage?.pixels;
  set mask(Uint8List? bytes) =>
      _grainCoverage = bytes == null ? null : _TextureCoverage.fromBytes(bytes);
  set shapePixels(Uint8List? bytes) =>
      _shapeCoverage = bytes == null ? null : _TextureCoverage.fromBytes(bytes);
  int shapeWidth = 0, shapeHeight = 0;
  late String shape, grainType;
  StampDynamics? dynamics;
  late bool smoothShape, smoothGrain, luminanceBlend, linearEmission;
  bool get emitsLinearLight => linearEmission && usesStamps && studio.buildUp &&
      (stampBlend == LayerBlendMode.add || stampBlend == LayerBlendMode.screen);
  late LayerBlendMode stampBlend;
  late double grainScale, grainDepth;
  TexturePosition texturePosition = TexturePosition.canvas;
  bool get grainOnCanvas => texturePosition == TexturePosition.canvas;
  set grainOnCanvas(bool v) =>
      texturePosition = v ? TexturePosition.canvas : TexturePosition.stamp;
  bool get supportsTexture =>
      !glassStroke && plume == null && pixelMode == null;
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
  late double pointSize, pencilGrain;
  late double shadeStart, shadeTransition, tiltSensitivity;
  double get fullShadeAngle => 1.2 - (1.2 - .08) * tiltSensitivity;

  double get shadeEnd => (shadeStart + shadeTransition).clamp(.115, 1.2);
  double get latestShadeStart => (shadeEnd - .035).clamp(.08, 1.1);

  void setShadeEnd(double radians) {
    if (radians.isFinite) {
      shadeTransition = (radians.clamp(shadeStart + .035, 1.2) - shadeStart)
          .clamp(.035, 1.12);
    }
  }

  void calibrateTilt(double radians) {
    if (!radians.isFinite) return;
    if (gradualTilt) {
      tiltSensitivity = (1.2 - radians.clamp(.08, 1.2)) / (1.2 - .08);
    } else {
      final end = shadeEnd;
      shadeStart = radians.clamp(.08, latestShadeStart);
      setShadeEnd(end);
    }
  }

  double widthAtSpeed(
    double pixelsPerSecond,
    double diameter, {
    bool erasing = false,
  }) {
    if (speedTaper == 0) return 1;
    if (dynamics != null) {
      return 1 - speedTaper * (pixelsPerSecond / 2500).clamp(0, .85);
    }
    if (configurableInk) {
      return 1 -
          .8 * speedTaper * (pixelsPerSecond / (18 * diameter)).clamp(0, 1);
    }
    final strength = !erasing && _engine == 'INK' ? .28 : .65;
    return 1 - strength * speedTaper * (pixelsPerSecond / 2500).clamp(0, 1);
  }

  double get stabilizationMs => 30 * stabilization;

  double number(String name) => (source[name] as num).toDouble();
  void reset() {
    _setTip(source);
    pointSize = number('pointSize');
    pencilGrain = number('grain');
    size = _validSize(number('size'));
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
    shadeStart = number('shadeStart');
    shadeTransition = number('shadeTransition');
    tiltSensitivity = number('tiltSensitivity');
    gradualTilt = source['tiltMode'] == 'GRADUAL';
  }

  Map<String, dynamic> preferences() => {
    'engine': _engine,
    if (pixelMode != null) 'pixelMode': pixelMode,
    ..._placementFields,
    ..._studioFields,
    if (style == TipStyle.soap) 'bubble': 'soap',
    if (style == TipStyle.bubble) 'bubble': true,
    if (style == TipStyle.glass) 'bubble': 'ribbon',
    if (plume != null) 'plume': plume!.fields,
    if (finish != null) 'material': finish!.fields,
    'version': _version,
    if (style == TipStyle.stamp) 'stamp': package()['stamp'],
    if (style == TipStyle.ink) 'ink': package()['ink'],
    'size': size,
    'opacity': opacity,
    'hardness': hardness,
    'spacing': spacing,
    'stabilization': stabilization,
    'minWidth': minWidth,
    'widthExponent': widthExponent,
    'opacityExponent': opacityExponent,
    'minOpacity': minOpacity,
    'speedTaper': speedTaper,
    'shadeSize': shadeSize,
    'pointSize': pointSize,
    'grain': pencilGrain,
    'shadeOpacity': shadeOpacity,
    'shadeStart': shadeStart,
    'shadeTransition': shadeTransition,
    'tiltSensitivity': tiltSensitivity,
    'gradualTilt': gradualTilt,
  };
  // Standard line and shading engines share footprint settings with stamps.
  // Keep the draft's pressure curves, masks and nib dimensions. The continuous
  // path, particle and tilt shading algorithms cannot serve as coverage masks.
  LibraryBrush stampCopy() {
    if (!supportsTexture || secondary != null) {
      throw const FormatException('Choose a single texture-capable tip.');
    }
    final copy = LibraryBrush.fromPackage(package());
    if (style != TipStyle.stamp) {
      copy.changeStyle(TipStyle.stamp);
      copy.applyTexture(textureFields);
      copy.studio = TipStudioSettings.read(studio.fields);
      copy.shape = inkRounding == 0 ? 'SQUARE' : 'ROUND';
      copy.angle = angle;
      copy.aspect = aspect;
      copy.flow = flow;
      copy.tiltSize = tiltSize;
      copy.spacing = spacing;
      copy.hardness = edgeHardness;
      if ((graphite || pencil) && grainType == 'NONE') {
        copy.grainType = 'GRAPHITE';
        copy.grainScale = 48;
        copy.grainDepth = pencil ? pencilGrain : 1;
      }
    }
    copy.separateStamps = true;
    return LibraryBrush.fromPackage(copy.package());
  }

  void saveDefault() {
    final current = package();
    source
      ..clear()
      ..addAll(current);
  }

  double _validSize(double value) => pixelMode == null
      ? value : value.roundToDouble().clamp(1, 32);

  // Size, pressure and other common controls follow the artist between
  // styles. Only the active style is written to a portable brush file.
  void changeStyle(TipStyle next, {Map<String, dynamic>? draft}) {
    if (next == style) return;
    final wasPixel = pixelMode != null;
    _setTip(draft ?? {
      'engine': switch (next) {
        TipStyle.pencil => 'PENCIL',
        TipStyle.airbrush => 'AIRBRUSH',
        _ => 'INK',
      },
      'version': next == TipStyle.ink ? 3 : 2,
      if (next == TipStyle.fur) 'plume': Plume.furRecipes['Fox']!.fields,
      if (next == TipStyle.fire) 'plume': Plume.fireRecipes['Bonfire']!.fields,
      if (next == TipStyle.pixel) 'pixelMode': 'pencil',
      if (next == TipStyle.glass) 'material': <String, dynamic>{},
      if (next == TipStyle.soap) 'bubble': 'soap',
      if (next == TipStyle.glass) 'bubble': 'ribbon',
      if (next == TipStyle.bubble) 'bubble': true,
      if (next == TipStyle.ink) 'ink': <String, dynamic>{},
      if (next == TipStyle.stamp)
        'stamp': <String, dynamic>{'flow': .7, 'grainDepth': .6},
    });
    size = _validSize(wasPixel ? (draft?['size'] as double? ?? size) : size);
    hardness = draft?['hardness'] as double? ??
        (next == TipStyle.airbrush ? .06 : 1.0);
    spacing = draft?['spacing'] as double? ?? switch (next) {
      TipStyle.fur => .22,
      TipStyle.fire => .16,
      TipStyle.stamp => .15,
      TipStyle.pencil => .09,
      TipStyle.airbrush => .08,
      _ => .06,
    };
  }

  void restore(Map<String, dynamic> prefs) {
    if (prefs['engine'] is String && prefs['version'] is int) {
      _setTip(prefs);
    } else if (prefs['stamp'] is Map || prefs['ink'] is Map) {
      _setTip({...source, ...prefs});
    }
    double value(String key, double fallback, double low, double high) {
      final input = prefs[key];
      return input is num && input.isFinite
          ? input.toDouble().clamp(low, high)
          : fallback;
    }

    pointSize = value('pointSize', pointSize, .5, 2);
    pencilGrain = value('grain', pencilGrain, 0, 1);
    size = _validSize(value('size', size, 1, 65536));
    hardness = value('hardness', hardness, 0, 1);
    opacity = value('opacity', opacity, .05, 1);
    spacing = value('spacing', spacing, .001, 2);
    stabilization = value('stabilization', stabilization, 0, 1);
    minWidth = value('minWidth', minWidth, .01, 1);
    widthExponent = value('widthExponent', widthExponent, .25, 2);
    opacityExponent = value('opacityExponent', opacityExponent, .25, 2);
    minOpacity = value('minOpacity', minOpacity, .01, 1);
    speedTaper = value('speedTaper', speedTaper, 0, 1);
    shadeSize = value('shadeSize', shadeSize, 0, 4);
    shadeOpacity = value('shadeOpacity', shadeOpacity, .2, 1);
    shadeStart = value('shadeStart', shadeStart, .0799, 1.1001);
    shadeTransition = value('shadeTransition', shadeTransition, .0349, 1.121);
    tiltSensitivity = value('tiltSensitivity', tiltSensitivity, 0, 1);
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
      final full = fullShadeAngle;
      final t = ((tilt - .02) / (full - .02)).clamp(0.0, 1.0);
      return 1 - math.pow(1 - t, 3).toDouble();
    }
    final t = ((tilt - shadeStart) / (shadeEnd - shadeStart)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  double shapeAt(double u, double v) {
    if (u.abs() > 1 || v.abs() > 1) return 0;
    if (shape == 'BRISTLES') {
      final x = ((u + 1) * 64).floor().clamp(0, 127);
      final y = ((v + 1) * 64).floor().clamp(0, 127);
      return (x * 17 + y ~/ 12) % 13 < 6 ? 1 : 20 / 255;
    }
    final texture = shapePixels;
    if (shape != 'IMAGE' || texture == null) return 1;
    if (smoothShape) {
      return smoothImageAt(texture, shapeWidth, shapeHeight, u, v);
    }
    final x = ((u + 1) * .5 * shapeWidth).floor().clamp(0, shapeWidth - 1),
        y = ((v + 1) * .5 * shapeHeight).floor().clamp(0, shapeHeight - 1);
    return texture[y * shapeWidth + x] / 255;
  }

  // The native BrushTip uses a repeating 64-pixel tile for procedural grains.
  // Cache its unscaled samples so changing depth never regenerates the pattern.
  static final _proceduralGrains = <String, Float32List>{};

  static Float32List _grainTile(String kind) {
    const side = 64;
    final values = Float32List(side * side);
    for (var index = 0; index < values.length; index++) {
      final x = index % side, y = index ~/ side;
      final noise = ((index * 1103515245 + 12345) >> 16 & 255) / 255;
      values[index] = switch (kind) {
        'LINES' => y % 8 < 3 ? .15 : 1,
        'PAPER' =>
          (.25 + .5 * noise + .25 * math.sin(x * .9) * math.sin(y * .7)).clamp(
            0,
            1,
          ),
        _ => noise,
      };
    }
    return values;
  }

  (String, double, double, Uint8List?, int, int, bool)? _grainSettings;
  StampGrainTile? _cachedGrain;

  StampGrainTile? get stampGrain=>grainTile(false);
  StampGrainTile? grainTile(bool raw) {
    final grainDepth=raw?1.0:this.grainDepth;
    if (!supportsTexture || grainType == 'NONE' || grainDepth == 0) return null;
    final native = grainType == 'GRAPHITE';
    final image = native
        ? nativeGraphiteGrain
        : grainType == 'IMAGE'
        ? mask
        : null;
    final width = native
        ? 256
        : image == null
        ? 64
        : maskWidth;
    final height = native
        ? 256
        : image == null
        ? 64
        : maskHeight;
    final settings = (grainType, grainDepth, grainScale, image, width, height, smoothGrain);
    if (settings == _grainSettings) return _cachedGrain;
    final Uint8List samples;
    if (image != null && grainDepth == 1) {
      samples = image;
    } else {
      final procedural = image == null
          ? _proceduralGrains.putIfAbsent(
              grainType,
              () => _grainTile(grainType),
            )
          : null;
      samples = Uint8List(width * height);
      for (var i = 0; i < samples.length; i++) {
        final value = image == null ? procedural![i] : image[i] / 255;
        samples[i] = ((1 - grainDepth + grainDepth * value) * 255).round();
      }
    }
    _grainSettings = settings;
    return _cachedGrain = StampGrainTile(samples, width, height, grainScale, smooth: smoothGrain);
  }

  double textureAt(int x, int y) =>
      stampGrain?.sample(x.toDouble(), y.toDouble()) ?? 1;

  static List<LibraryBrush> parse(String json) => (jsonDecode(json) as List)
      .cast<Map<String, dynamic>>()
      .map(LibraryBrush._)
      .toList();
}

class StampGrainTile {
  StampGrainTile(this.samples, this.width, this.height, this.period,
      {this.smooth = false});
  final bool smooth;
  final Uint8List samples;
  final int width, height;
  final double period;
  // Power-of-two repeat lets integer document coordinates address the
  // original mask exactly, including its off pixels.
  bool get unitGrid => !smooth && width == height && period == width &&
      (width & (width - 1)) == 0;

  late final bool binaryGrid = width == height && period == width &&
      (width & (width - 1)) == 0 &&
      samples.every((sample) => sample == 0 || sample == 255);

  double sample(double x, double y) {
    if (smooth) {
      return _linearMask(samples, width, height,
          x / period * width - .5, y / period * height - .5, repeat: true);
    }
    final col = (x / period * width).floor() % width;
    final row = (y / period * height).floor() % height;
    return samples[row * width + col] / 255;
  }

  // Keep the average coverage of repeated dots when a preview pixel spans
  // several document pixels. Filter the repeating grain once per dab.
  StampGrainTile filteredForPreview(double footprint) {
    if (footprint <= 1) return this;
    final columns = (footprint / period * width).round().clamp(1, width);
    final rows = (footprint / period * height).round().clamp(1, height);
    if (columns == 1 && rows == 1) return this;

    Uint8List filter(Uint8List input, int length, int lines, int step, int span) {
      if (span == 1) return input;
      final output = Uint8List(input.length);
      for (var line = 0; line < lines; line++) {
        final start = step == 1 ? line * length : line;
        var first = length - span ~/ 2;
        var sum = 0;
        for (var i = 0; i < span; i++) {
          sum += input[start + ((first + i) % length) * step];
        }
        for (var i = 0; i < length; i++) {
          output[start + i * step] = (sum + span ~/ 2) ~/ span;
          sum += input[start + ((first + span) % length) * step] -
              input[start + (first % length) * step];
          first++;
        }
      }
      return output;
    }

    final horizontal = filter(samples, width, height, 1, columns);
    return StampGrainTile(
      filter(horizontal, height, width, width, rows),
      width,
      height,
      period,
      smooth: smooth,
    );
  }
}

// Sample at texel centers. Shape edges clamp, repeating grain wraps across
// both seams, including negative coordinates on a rotated path.
// Stamps call this only inside [-1,1]. Keep the border on the clamped
// sampler, and read the four adjacent texels directly everywhere else.
@pragma('vm:prefer-inline')
double smoothImageAt(Uint8List data, int w, int h, double u, double v) {
  final x = (u + 1) * .5 * w - .5, y = (v + 1) * .5 * h - .5;
  final i = x.floor(), j = y.floor();
  if (i < 0 || j < 0 || i + 1 >= w || j + 1 >= h) {
    return _linearMask(data, w, h, x, y, repeat: false);
  }
  final p = j * w + i;
  final a = data[p], b = data[p + 1], c = data[p + w], d = data[p + w + 1];
  if ((a | b | c | d) == 0) return 0;
  final tx = x - i, ty = y - j;
  return ((a * (1 - tx) + b * tx) * (1 - ty) + (c * (1 - tx) + d * tx) * ty) / 255;
}

double _linearMask(Uint8List pixels, int w, int h, double x, double y,
    {required bool repeat}) {
  final i = x.floor(), j = y.floor(), tx = x - i, ty = y - j;
  // Interior samples need neither clamps nor wrapping. For repeating
  // textures wrap each axis once, including at negative document positions.
  int x0, x1, y0, y1;
  if (repeat) {
    x0 = (w & (w - 1)) == 0 ? i & (w - 1) : i % w;
    x1 = x0 + 1 == w ? 0 : x0 + 1;
    final row = (h & (h - 1)) == 0 ? j & (h - 1) : j % h;
    y0 = row * w;
    y1 = row + 1 == h ? 0 : y0 + w;
  } else {
    x0 = i.clamp(0, w - 1);
    x1 = (i + 1).clamp(0, w - 1);
    y0 = j.clamp(0, h - 1) * w;
    y1 = (j + 1).clamp(0, h - 1) * w;
  }
  final tl = pixels[y0 + x0], tr = pixels[y0 + x1], bl = pixels[y1 + x0], br = pixels[y1 + x1];
  if ((tl | tr | bl | br) == 0) return 0;
  final a = tl * (1 - tx) + tr * tx;
  final b = bl * (1 - tx) + br * tx;
  return (a * (1 - ty) + b * ty) / 255;
}
